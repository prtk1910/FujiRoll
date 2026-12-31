#define main unused_cli
#include "libfuji/src/cli.c"
#undef main
#include <ctype.h>
#include <sys/stat.h>
#include <errno.h>
static int chunk(void *f,void *buf,unsigned len,unsigned offset,unsigned total){
 return offset>total || len>total-offset || ftell(f)!=offset || fwrite(buf,1,len,f)!=len;
}
int main(void){
 if(mkdir(".fuji-roll-thumbs",0700) && errno!=EEXIST) return 9;
 signal(SIGPIPE,SIG_IGN);
 struct PtpRuntime *r=ptp_new(PTP_IP_USB);
 fuji_reset_ptp(r);
 r->priv->transport=FUJI_FEATURE_WIRELESS_COMM;
 strlcpy(r->priv->ip_address,FUJI_PTP_IP,sizeof r->priv->ip_address);
 if(ptpip_connect(r,FUJI_PTP_IP,FUJI_CMD_IP_PORT,0)) return 2;
 if(fuji_setup(r,"FujiRoll")) return 3;
 int count=r->priv->num_objects;
 if(count<0) return 4;
 struct item {int handle; char name[160];};
 struct item *items=calloc(count+1,sizeof *items);
 if(!items) return 4;
 int used=0;
 for(int i=0;i<count && access(".fuji-roll-stop",F_OK);i++){
  fprintf(stderr,"Checking %d of %d\n",i+1,count);
  int h=fuji_to_oh(r,i);
  struct PtpObjectInfo o={0};
  if(h==-1 || ptp_get_object_info(r,h,&o)) return 5;
  o.filename[sizeof o.filename-1]=0;
  char *ext=strrchr(o.filename,'.');
  int raw=ext && !strcasecmp(ext,".raf");
  if(!raw && o.obj_format!=PTP_OF_JPEG) continue;
  char name[160];
  snprintf(name,sizeof name,"%.31s_%.63s",o.date_created,o.filename);
  for(char *p=name;*p;p++) if(!isalnum((unsigned char)*p)&&*p!='-') *p='_';
  strcat(name,raw?".raf":".jpg");
  char path[200];
  snprintf(path,sizeof path,".fuji-roll-thumbs/%s",name);
  if(access(path,F_OK)){
   unsigned offset=0,len=0;
   ptp_mutex_lock(r);
   int err=fuji_get_thumb(r,h,&offset,&len);
   if(!err && len && offset+len<=ptp_get_payload_length(r)){
    FILE *out=fopen(".fuji-roll-preview","wb");
    if(out){
     size_t written=fwrite((unsigned char*)ptp_get_payload(r)+offset,1,len,out);
     if(fclose(out) || written!=len || rename(".fuji-roll-preview",path)) { perror("Preview cache"); return 9; }
    }
   }
   ptp_mutex_unlock(r);
   if(err) return 8;
  }
  items[used].handle=h;
  strcpy(items[used++].name,name);
  fprintf(stderr,"Photo %s\n",name);
 }
 fprintf(stderr,"Ready\n");
 char name[160];
 while(fgets(name,sizeof name,stdin)){
  name[strcspn(name,"\n")]=0;
  if(!*name || !access(".fuji-roll-stop",F_OK)) break;
  int h=-1;
  for(int j=0;j<used;j++) if(!strcmp(items[j].name,name)){h=items[j].handle;break;}
  if(h==-1 || !access(name,F_OK)) continue;
  fprintf(stderr,"Saving %s\n",name);
  FILE *f=fopen(".fuji-roll-part","w+b");
  if(!f) return 6;
  int rc=fuji_download_file(r,h,chunk,f);
  rewind(f);
  unsigned char header[16]={0};
  size_t size=fread(header,1,sizeof header,f);
  int valid=size==16 && (strstr(name,".raf") ? !memcmp(header,"FUJIFILMCCD-RAW ",16) : header[0]==255 && header[1]==216);
  if(fclose(f)||rc||!valid||rename(".fuji-roll-part",name)) return 7;
 }
 ptp_report_error(r,"Done",0);
 return 0;
}
