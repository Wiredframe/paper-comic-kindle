// pcsmb: Samba-Zugriff für Paper Comic (libsmb2, statisch für den Kindle gebaut).
//   pcsmb [-a passwortdatei] ls  smb://user@host/share/pfad          -> "größe\tmtime\trelpfad" je CBZ, rekursiv
//   pcsmb [-a passwortdatei] get smb://user@host/share/pfad/heft.cbz ziel
//        lädt nach ziel.part, meldet "PROGRESS geladen gesamt", benennt erst bei Erfolg um.
// Das Passwort steht in einer Datei (erste Zeile), nie auf der Kommandozeile.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
#include <time.h>
#include <sys/types.h>
#include "smb2.h"
#include "libsmb2.h"

static struct smb2_context *smb2;

static int fail(const char *what) {
  fprintf(stderr, "FEHLER %s: %s\n", what, smb2_get_error(smb2));
  return 2;
}

static int is_cbz(const char *n) {
  size_t l = strlen(n);
  return l > 4 && strcasecmp(n + l - 4, ".cbz") == 0;
}

static int list(const char *base, const char *rel) {
  char path[4096];
  if (*rel) snprintf(path, sizeof path, "%s%s%s", base, *base ? "/" : "", rel);
  else snprintf(path, sizeof path, "%s", base);
  struct smb2dir *dir = smb2_opendir(smb2, path);
  if (!dir) return fail("opendir");
  struct smb2dirent *e;
  while ((e = smb2_readdir(smb2, dir))) {
    if (e->name[0] == '.') continue;
    char r[4096];
    snprintf(r, sizeof r, "%s%s%s", rel, *rel ? "/" : "", e->name);
    if (e->st.smb2_type == SMB2_TYPE_DIRECTORY) list(base, r);
    else if (is_cbz(e->name)) printf("%llu\t%llu\t%s\n", (unsigned long long)e->st.smb2_size, (unsigned long long)e->st.smb2_mtime, r);
  }
  smb2_closedir(smb2, dir);
  return 0;
}

static int get(const char *path, const char *dest) {
  struct smb2_stat_64 st;
  if (smb2_stat(smb2, path, &st) < 0) return fail("stat");
  struct smb2fh *fh = smb2_open(smb2, path, O_RDONLY);
  if (!fh) return fail("open");
  char part[4096];
  snprintf(part, sizeof part, "%s.part", dest);
  FILE *out = fopen(part, "wb");
  if (!out) { perror(part); return 2; }
  static uint8_t buf[1024 * 1024];
  uint64_t pos = 0, last = 0;
  for (;;) {
    int n = smb2_pread(smb2, fh, buf, sizeof buf, pos);
    if (n == -EAGAIN) continue;
    if (n < 0) { fclose(out); unlink(part); return fail("read"); }
    if (n == 0) break;
    if (fwrite(buf, 1, n, out) != (size_t)n) { perror(part); fclose(out); unlink(part); return 2; }
    pos += n;
    if (pos - last >= 2 * 1024 * 1024 || pos == st.smb2_size) {
      printf("PROGRESS %llu %llu\n", (unsigned long long)pos, (unsigned long long)st.smb2_size);
      fflush(stdout);
      last = pos;
    }
  }
  smb2_close(smb2, fh);
  if (fclose(out) || pos != st.smb2_size) { unlink(part); fprintf(stderr, "FEHLER unvollständig\n"); return 2; }
  if (rename(part, dest)) { perror(dest); return 2; }
  printf("OK %llu\n", (unsigned long long)pos);
  return 0;
}

int main(int argc, char **argv) {
  const char *auth = NULL;
  int i = 1;
  if (argc > 2 && !strcmp(argv[1], "-a")) { auth = argv[2]; i = 3; }
  if (argc - i < 2 || (!strcmp(argv[i], "get") && argc - i < 3)) {
    fprintf(stderr, "pcsmb [-a passwortdatei] ls <smb-url> | get <smb-url> <ziel>\n");
    return 1;
  }
  smb2 = smb2_init_context();
  struct smb2_url *url = smb2_parse_url(smb2, argv[i + 1]);
  if (!url) return fail("url");
  if (url->domain) smb2_set_domain(smb2, url->domain);
  if (auth) {
    FILE *f = fopen(auth, "r");
    char pw[512] = "";
    if (f) { if (fgets(pw, sizeof pw, f)) pw[strcspn(pw, "\r\n")] = 0; fclose(f); }
    smb2_set_password(smb2, pw);
    memset(pw, 0, sizeof pw);
  }
  smb2_set_security_mode(smb2, SMB2_NEGOTIATE_SIGNING_ENABLED);
  smb2_set_timeout(smb2, 20);
  if (smb2_connect_share(smb2, url->server, url->share, url->user) != 0) return fail("verbinden");
  int rc = !strcmp(argv[i], "ls") ? list(url->path ? url->path : "", "") : get(url->path, argv[i + 2]);
  smb2_disconnect_share(smb2);
  smb2_destroy_url(url);
  smb2_destroy_context(smb2);
  return rc;
}
