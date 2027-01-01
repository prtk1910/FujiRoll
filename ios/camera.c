#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <libpict.h>
#include <fuji.h>
#include <app.h>
#include <signal.h>
#include <unistd.h>
#include <stdatomic.h>

// Callbacks adapted from libfuji's CLI (see FujiLicense.txt).
// Suppress protocol and camera details in the device console.
void ptp_verbose_log(struct PtpRuntime *r, const char *fmt, ...) {}
void ptp_error_log(struct PtpRuntime *r, const char *fmt, ...) {}
void ptp_panic(const char *fmt, ...) { abort(); }
void plat_dbg(char *fmt, ...) {}
void app_print(struct PtpRuntime *r, char *fmt, ...) {}

int fuji_discovery_check_cancel(struct PtpRuntime *r) {return 0;}
void app_report_download_speed(struct PtpRuntime *r, long time, size_t size) {}
int app_check_thread_cancel(struct PtpRuntime *r) {return 0;}
int plat_update_object_info(struct PtpRuntime *r, int handle, const struct PtpObjectInfo *oi) {return 0;}
int app_ptp_download_file(struct PtpRuntime *r, struct PtpObjectInfo *oi, int object_id, unsigned int max_chunk_size, int index) {
	return 0;
}
void app_update_storage_info(struct PtpRuntime *r) {}
int app_queue_file_for_download(struct PtpRuntime *r, int object_id) { return -1; }
void app_send_cam_name(struct PtpRuntime *r, const char *name) {}
#include <ctype.h>
#include "bridge.h"
void fuji_ptp_close(struct PtpRuntime *);
static struct PtpRuntime *cam;
static int active;
void camera_close(void){
 if(!cam)return;
 if(active)ptp_report_error(cam,"Done",0);
 fuji_ptp_close(cam); cam=NULL;active=0;
}
int camera_open(void){
 camera_close();
 signal(SIGPIPE,SIG_IGN);
 cam=ptp_new(PTP_IP_USB);
 fuji_reset_ptp(cam);
 cam->priv->transport=FUJI_FEATURE_WIRELESS_COMM;
 strlcpy(cam->priv->ip_address,FUJI_PTP_IP,sizeof cam->priv->ip_address);
 if(ptpip_connect(cam,FUJI_PTP_IP,FUJI_CMD_IP_PORT,0))return -1;
 if(fuji_setup(cam,"FujiRoll"))return -2;
 active=1;
 return cam->priv->num_objects;
}
// File extension to save as, or NULL for anything that is not a JPEG or a movie.
static const char *kind(const struct PtpObjectInfo *o){
 const char *ext=strrchr(o->filename,'.');
 if(ext&&!strcasecmp(ext,".raf"))return NULL;
 if(o->obj_format==PTP_OF_MOV || (ext&&!strcasecmp(ext,".mov")))return "mov";
 return o->obj_format==PTP_OF_JPEG ? "jpg" : NULL;
}
int camera_item(int index,char *name,const char *cache,unsigned *size){
 struct PtpRuntime *r=cam;
 int h=fuji_to_oh(r,index);
 struct PtpObjectInfo o={0};
 if(h==-1 || ptp_get_object_info(r,h,&o))return -1;
 o.filename[63]=0;
 const char *type=kind(&o);
 if(!type)return 0;
 *size=o.compressed_size;
 snprintf(name,160,"%.31s_%.63s",o.date_created,o.filename);
 for(char *p=name;*p;p++)if(!isalnum((unsigned char)*p)&&*p!='-')*p='_';
 strcat(name,".");strcat(name,type);
 char path[1024];
 snprintf(path,sizeof path,"%s/%s",cache,name);
 if(access(path,F_OK)){
  unsigned off=0,len=0;
  ptp_mutex_lock(r);
  int rc=fuji_get_thumb(r,h,&off,&len);
  size_t n=ptp_get_payload_length(r);
  if(!rc&&len&&off<=n&&len<=n-off){
   FILE *f=fopen(path,"wb");
   if(f){size_t written=fwrite((char*)ptp_get_payload(r)+off,1,len,f);if(fclose(f)||written!=len)unlink(path);}
  }
  ptp_mutex_unlock(r);
  if(rc)return -1;
 }
 return 1;
}
// fuji_download_file can return 0 after a failed or cancelled transfer, so count the bytes here.
struct Save{FILE *f;unsigned long long done,total;};
static atomic_int cancelled,percent;
void camera_cancel(int on){cancelled=on;}
int camera_progress(void){return percent;}
static int chunk(void *arg,void *buf,unsigned len,unsigned offset,unsigned total){
 struct Save *s=arg;
 if(cancelled || offset>total || len>total-offset || s->done!=offset || fwrite(buf,1,len,s->f)!=len)return 1;
 s->done+=len;s->total=total;
 percent=(int)(s->done*100/total);
 return 0;
}
static int valid(FILE *f,const char *type){
 unsigned char h[16]={0};
 rewind(f);
 if(fread(h,1,sizeof h,f)!=sizeof h)return 0;
 if(!strcmp(type,"mov")){
  const char *atoms[]={"ftyp","moov","mdat","wide","free","skip"};
  for(int i=0;i<6;i++)if(!memcmp(h+4,atoms[i],4))return 1;
  return 0;
 }
 return h[0]==255&&h[1]==216;
}
int camera_save(int index,const char *path){
 FILE *f=fopen(path,"w+b");
 if(!f)return -1;
 const char *type=strrchr(path,'.');
 struct Save s={f,0,0};
 percent=0;
 int rc=fuji_download_file(cam,fuji_to_oh(cam,index),chunk,&s);
 // A size of 0xffffffff means the real size does not fit in the protocol's 32 bits.
 int ok=s.total&&s.done==s.total&&s.total!=0xffffffffu&&!fflush(f)&&type&&valid(f,type+1);
 return fclose(f)||rc||!ok;
}
