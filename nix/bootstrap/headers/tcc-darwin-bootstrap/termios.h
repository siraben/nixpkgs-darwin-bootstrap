#ifndef _DARWIN_BOOTSTRAP_TERMIOS_H
#define _DARWIN_BOOTSTRAP_TERMIOS_H
typedef unsigned long tcflag_t;
typedef unsigned char cc_t;
typedef unsigned long speed_t;
#define NCCS 20
struct termios
{
    tcflag_t c_iflag, c_oflag, c_cflag, c_lflag;
    cc_t c_cc[NCCS];
    speed_t c_ispeed, c_ospeed;
};

/* Darwin terminal flags and control character slots. */
#define ISTRIP 0x20
#define INLCR 0x40
#define IGNCR 0x80
#define ICRNL 0x100
#define IXON 0x200
#define IXOFF 0x400

#define OPOST 1
#define ONLCR 2

#define CSIZE 0x300
#define CS8 0x300
#define CREAD 0x800
#define PARENB 0x1000

#define ECHOE 2
#define ECHOK 4
#define ECHO 8
#define ECHONL 16
#define ISIG 0x80
#define ICANON 0x100
#define IEXTEN 0x400

#define VEOF 0
#define VERASE 3
#define VKILL 5
#define VINTR 8
#define VQUIT 9
#define VSUSP 10
#define VSTART 12
#define VSTOP 13
#define VMIN 16
#define VTIME 17

#define TCSANOW 0
#define TCSADRAIN 1
#define TCSAFLUSH 2

#ifdef __cplusplus
extern "C"
{
#endif
    int tcgetattr(int fd, struct termios *);
    int tcsetattr(int fd, int, const struct termios *);
#ifdef __cplusplus
}
#endif
#endif
