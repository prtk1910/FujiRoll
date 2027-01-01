int camera_open(void);
int camera_item(int index, char *name,const char *cache,unsigned *size);
int camera_save(int index,const char *path);
int camera_progress(void);
void camera_cancel(int on);
void camera_close(void);
