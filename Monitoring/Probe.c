#include <sys/resource.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <unistd.h>
#include <time.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
static double seconds(void){
    return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1.0e9;
}
int main(int argc, char **argv) {
    if(argc != 4) return 1;
    const int pid=atoi(argv[1]);
    if(pid<=0) return 1;
    char name[PROC_PIDPATHINFO_MAXSIZE];
    if(proc_pidpath(pid,name,sizeof(name))<=0 || strcmp(name,argv[2])) return 2;
    FILE *csv=fopen(argv[3],"wx");
    if(!csv){perror("csv");return 3;}
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    const double tick=(double)scale.numer/scale.denom/1e9;
    const double start=seconds();
    uint64_t launched=0;
    fprintf(csv,"unix_s,elapsed_s,pid,footprint_bytes,rss_bytes,cpu_s,read_bytes,write_bytes,life_peak_bytes,start_ticks,status\n");
    for(;;){
        struct rusage_info_v4 info={0};
        int failed=proc_pid_rusage(pid,RUSAGE_INFO_V4,(rusage_info_t *)&info);
        double t=seconds()-start;
        double now=clock_gettime_nsec_np(CLOCK_REALTIME)/1e9;
        if(failed || (launched && launched!=info.ri_proc_start_abstime)) {
            fprintf(csv,"%.3f,%.3f,%d,,,,,,,,interrupted\n",now,t,pid);
            fclose(csv); return 4;
        }
        launched=info.ri_proc_start_abstime;
        fprintf(csv,"%.3f,%.3f,%d,%llu,%llu,%.6f,%llu,%llu,%llu,%llu,%s\n",now,t,pid,
            info.ri_phys_footprint,info.ri_resident_size,(info.ri_user_time+info.ri_system_time)*tick,
            info.ri_diskio_bytesread,info.ri_diskio_byteswritten,info.ri_lifetime_max_phys_footprint,launched,
            t>=3600?"complete":"running");
        if(fflush(csv)!=0) return 5;
        if(t>=3600)break;
        double goal=start+fmin(3600,floor(t)+1);
        double delay=goal-seconds();
        if(delay>0) usleep((useconds_t)(delay*1000000));
    }
    fclose(csv);
}
