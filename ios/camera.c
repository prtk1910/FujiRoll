#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <libpict.h>
#include <fuji.h>
#include <app.h>
#include <signal.h>
#include <unistd.h>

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
int camera_item(int index,char *name,const char *cache){
 struct PtpRuntime *r=cam;
 int h=fuji_to_oh(r,index);
 struct PtpObjectInfo o={0};
 if(h==-1 || ptp_get_object_info(r,h,&o))return -1;
 o.filename[63]=0;
 char *ext=strrchr(o.filename,'.');
 if(o.obj_format!=PTP_OF_JPEG || (ext&&!strcasecmp(ext,".raf")))return 0;
 snprintf(name,160,"%.31s_%.63s",o.date_created,o.filename);
 for(char *p=name;*p;p++)if(!isalnum((unsigned char)*p)&&*p!='-')*p='_';
 strcat(name,".jpg");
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
static int chunk(void *f,void *buf,unsigned len,unsigned offset,unsigned total){
 return offset>total || len>total-offset || ftell(f)!=offset || fwrite(buf,1,len,f)!=len;
}
int camera_save(int index,const char *path){
 FILE *f=fopen(path,"w+b");
 if(!f)return -1;
 int rc=fuji_download_file(cam,fuji_to_oh(cam,index),chunk,f);
 rewind(f);
 int ok=fgetc(f)==255&&fgetc(f)==216;
 return fclose(f)||rc||!ok;
}
