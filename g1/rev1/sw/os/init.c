/* Aurora OS: process 1. Mounts the file systems, starts the assistant on the
 * console and the network script, keeps them running, and shuts the machine down cleanly on SIGTERM
 * (power off) or SIGINT (restart). */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static void msg(const char *s) { dprintf(1, "aurora-init: %s\n", s); }

static pid_t start(char *const argv[])
{
	pid_t p = fork();

	if (p)
		return p;
	sigset_t none;
	sigemptyset(&none);
	sigprocmask(SIG_SETMASK, &none, NULL);
	setsid();
	char *env[] = { "PATH=/bin", "HOME=/data", "TERM=vt100", NULL };
	execve(argv[0], argv, env);
	_exit(127);
}

static void mount_data(void)
{
	/* the storage is probed in the background: give it three seconds */
	for (int i = 0; i < 30; i++) {
		if (!access("/dev/mmcblk0p1", F_OK)) {
			if (!mount("/dev/mmcblk0p1", "/data", "ext4", MS_NOATIME, NULL)) {
				mkdir("/data/photos", 0755);
				msg("storage mounted on /data");
			} else
				dprintf(1, "aurora-init: storage: %s\n", strerror(errno));
			return;
		}
		nanosleep(&(struct timespec){ .tv_nsec = 100000000 }, NULL);
	}
	msg("no storage, /data is empty");
}

int main(void)
{
	sigset_t set;
	int sig;

	sigemptyset(&set);
	sigaddset(&set, SIGCHLD); sigaddset(&set, SIGTERM); sigaddset(&set, SIGINT);
	sigprocmask(SIG_BLOCK, &set, NULL);

	mount("proc", "/proc", "proc", 0, NULL);
	mount("sysfs", "/sys", "sysfs", 0, NULL);
	mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	mount("tmpfs", "/tmp", "tmpfs", 0, "size=16m");
	int c = open("/dev/console", O_RDWR);
	if (c >= 0) { dup2(c, 0); dup2(c, 1); dup2(c, 2); if (c > 2) close(c); }
	reboot(RB_DISABLE_CAD);
	msg("Aurora OS starting");
	mount_data();

	char *const shell[] = { "/bin/aurora", NULL };
	char *const netd[] = { "/bin/netd", NULL };
	pid_t pid = start(shell), net = start(netd);
	for (;;) {
		sigwait(&set, &sig);
		if (sig == SIGCHLD) {
			pid_t p;
			while ((p = waitpid(-1, NULL, WNOHANG)) > 0)
				if (p == pid) {
					msg("assistant stopped, starting it again");
					sleep(1);
					pid = start(shell);
				} else if (p == net) {
					sleep(1);
					net = start(netd);
				}
			continue;
		}
		kill(-1, SIGTERM);
		nanosleep(&(struct timespec){ .tv_nsec = 100000000 }, NULL);
		kill(-1, SIGKILL);
		sync();
		if (umount("/data") && errno != EINVAL)
			mount(NULL, "/data", NULL, MS_REMOUNT | MS_RDONLY, NULL);
		msg(sig == SIGTERM ? "power off" : "restart");
		reboot(sig == SIGTERM ? RB_POWER_OFF : RB_AUTOBOOT);
	}
}
