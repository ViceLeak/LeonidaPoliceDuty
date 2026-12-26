/* Original minimal Windows x64 bootstrap for Leonida Police Duty. */
typedef unsigned short W;
typedef unsigned int D;
typedef unsigned long long U;
typedef void *H;
typedef int B;
#define NULL ((void*)0)
#define Q(x) ((U)(x))
/* IAT: each DLL has a null terminator. Filled by the PE loader. */
void *volatile winapi_iat[17] = {(void*)1};
#define API(n,t) ((t)winapi_iat[n])
typedef D (*GetSystemDirectoryW_t)(W*,D);
typedef D (*GetEnvironmentVariableW_t)(const W*,W*,D);
typedef D (*GetFileAttributesW_t)(const W*);
typedef D (*GetTempPathW_t)(D,W*);
typedef unsigned int (*GetTempFileNameW_t)(const W*,const W*,unsigned int,W*);
typedef B (*MoveFileW_t)(const W*,const W*);
typedef H (*CreateFileW_t)(const W*,D,D,void*,D,D,H);
typedef B (*WriteFile_t)(H,const void*,D,D*,void*);
typedef B (*CloseHandle_t)(H);
typedef B (*CreateProcessW_t)(const W*,W*,void*,void*,B,D,void*,const W*,void*,void*);
typedef D (*WaitForSingleObject_t)(H,D);
typedef B (*GetExitCodeProcess_t)(H,D*);
typedef B (*DeleteFileW_t)(const W*);
typedef void (*ExitProcess_t)(D);
typedef int (*MessageBoxW_t)(H,const W*,const W*,D);
#define SysDir API(0,GetSystemDirectoryW_t)
#define Env API(1,GetEnvironmentVariableW_t)
#define Attr API(2,GetFileAttributesW_t)
#define TempPath API(3,GetTempPathW_t)
#define TempFile API(4,GetTempFileNameW_t)
#define Move API(5,MoveFileW_t)
#define CreateFile API(6,CreateFileW_t)
#define Write API(7,WriteFile_t)
#define Close API(8,CloseHandle_t)
#define Spawn API(9,CreateProcessW_t)
#define Wait API(10,WaitForSingleObject_t)
#define ExitCode API(11,GetExitCodeProcess_t)
#define Delete API(12,DeleteFileW_t)
#define Exit API(13,ExitProcess_t)
#define Msg API(15,MessageBoxW_t)
#define L(s) ((const W*)L##s)
typedef struct {D cb; W *reserved,*desktop,*title; D x,y,xsize,ysize,xcount,ycount,fill,flags; W show,extraSize; unsigned char *extra; H in,out,err;} STARTUP;
typedef struct {H process,thread; D pid,tid;} PROCESS;
typedef char sizecheck[(sizeof(STARTUP)==104 && sizeof(PROCESS)==24)?1:-1];
static W powershell[520], script[520], tmp[520], folder[520], command[2048];
static STARTUP si;
static PROCESS pi;
static D length(const W *s){D n=0;while(s[n])n++;return n;}
static B append(W *dst,D cap,const W *src){D n=length(dst),m=length(src);if(n+m>=cap)return 0;for(D i=0;i<=m;i++)dst[n+i]=src[i];return 1;}
static void fail(const W* message){Msg(NULL,message,L("Leonida Police Duty"),0x10);Exit(1);for(;;){}}
#ifdef SETUP
#include "setup_payload.h"
#endif
void entry(void) {
    D n=SysDir(powershell,520);
    if(!n||n>=520||!append(powershell,520,L("\\WindowsPowerShell\\v1.0\\powershell.exe")))fail(L("Windows PowerShell 5.1 introuvable."));
    if(Attr(powershell)==0xffffffffU)fail(L("Windows PowerShell 5.1 introuvable."));
#ifdef SETUP
    n=TempPath(520,folder);
    if(!n||n>240||!TempFile(folder,L("LPD"),0,tmp))fail(L("Impossible de creer les fichiers temporaires."));
    if(!append(script,520,tmp)||!append(script,520,L(".ps1"))||!Move(tmp,script)){Delete(tmp);fail(L("Preparation installeur impossible."));}
    H f=CreateFile(script,0x40000000U,0,NULL,2,0x80,NULL);
    if(f==(H)(U)-1){Delete(script);fail(L("Impossible de preparer le script."));}
    D written=0;
    B ok=Write(f,setup_payload,(D)sizeof(setup_payload),&written,NULL);
    Close(f);
    if(!ok||written!=sizeof(setup_payload)){Delete(script);fail(L("Ecriture incomplete."));}
#else
    n=Env(L("LOCALAPPDATA"),script,520);
    if(!n||n>=520||!append(script,520,L("\\ViceLagon\\LeonidaPoliceDuty\\Launcher.ps1"))||Attr(script)==0xffffffffU)fail(L("Installation Leonida Police Duty introuvable."));
#endif
    if(!append(command,2048,L("\""))||!append(command,2048,powershell)||!append(command,2048,L("\" -NoProfile -STA -ExecutionPolicy RemoteSigned -File \""))||!append(command,2048,script)||!append(command,2048,L("\""))){
#ifdef SETUP
        Delete(script);
#endif
        fail(L("Chemin trop long."));
    }
    si.cb=sizeof(si);
    if(!Spawn(powershell,command,NULL,NULL,0,0x08000000U,NULL,NULL,&si,&pi)){
#ifdef SETUP
        Delete(script);
#endif
        fail(L("Impossible de demarrer PowerShell."));
    }
    Close(pi.thread);
#ifdef SETUP
    D result=1;
    Wait(pi.process,0xffffffffU);
    ExitCode(pi.process,&result);
    Close(pi.process);
    Delete(script);
    Exit(result);
#else
    Close(pi.process);
    Exit(0);
#endif
    for(;;){}
}
