/* Host harness for yquake2/src/backends/unix/signalhandler.c: the real file is
   compiled in. registerHandler() must make SIGTERM, SIGINT and SIGHUP only set
   quitnextframe (a repeat changes nothing), and leave the crash handlers. */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>

volatile sig_atomic_t quitnextframe = 0;
void registerHandler(void);

static int failed;
static void check(int ok, const char *what)
{
	printf("  %s  %s\n", ok ? "ok  " : "FAIL", what);
	if (!ok) failed = 1;
}

int main(void)
{
	static const int sigs[] = { SIGTERM, SIGINT, SIGHUP };
	static const char *names[] = { "SIGTERM", "SIGINT", "SIGHUP" };
	int i;

	registerHandler();
	for (i = 0; i < 3; i++)
	{
		quitnextframe = 0;
		raise(sigs[i]);
		check(quitnextframe == 1, names[i]);
		raise(sigs[i]);
		check(quitnextframe == 1, "repeat is harmless");
	}
	{
		struct sigaction sa;
		sigaction(SIGSEGV, NULL, &sa);
		check(sa.sa_handler != SIG_DFL && sa.sa_handler != SIG_IGN, "SIGSEGV crash handler kept");
		sigaction(SIGTERM, NULL, &sa);
		check(sa.sa_handler != SIG_DFL && sa.sa_handler != SIG_IGN, "SIGTERM handled");
	}
	return failed;
}
