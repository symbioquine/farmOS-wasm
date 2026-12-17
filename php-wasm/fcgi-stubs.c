
/* FastCGI plane stubs (step 07 static-opcache worker build).
 * cgi_main.c references the FastCGI plane, but the browser worker never
 * serves FastCGI.  Without definitions these stay undefined imports and the
 * side-module glue crashes in reportUndefinedSymbols() when loading shared
 * libraries.  The worker only enters the CGI lifecycle via
 * wasm_sapi_cgi_main(), which never touches these. */
#include "main/fastcgi.h"

int fcgi_init(void) { return 0; }
void fcgi_shutdown(void) {}
int fcgi_is_fastcgi(void) { return 0; }
int fcgi_is_closed(fcgi_request *req) { (void)req; return 1; }
void fcgi_close(fcgi_request *req, int force, int destroy) { (void)req; (void)force; (void)destroy; }
int fcgi_in_shutdown(void) { return 0; }
void fcgi_terminate(void) {}
int fcgi_listen(const char *path, int backlog) { (void)path; (void)backlog; return -1; }
fcgi_request* fcgi_init_request(int listen_socket, void(*on_accept)(void), void(*on_read)(void), void(*on_close)(void)) { (void)listen_socket; (void)on_accept; (void)on_read; (void)on_close; return NULL; }
void fcgi_destroy_request(fcgi_request *req) { (void)req; }
void fcgi_set_allowed_clients(char *ip) { (void)ip; }
int fcgi_accept_request(fcgi_request *req) { (void)req; return -1; }
int fcgi_finish_request(fcgi_request *req, int force_close) { (void)req; (void)force_close; return 0; }
const char *fcgi_get_last_client_ip(void) { return ""; }
void fcgi_set_in_shutdown(int new_value) { (void)new_value; }
void fcgi_request_set_keep(fcgi_request *req, int new_value) { (void)req; (void)new_value; }
#ifndef HAVE_ATTRIBUTE_WEAK
void fcgi_set_logger(fcgi_logger lg) { (void)lg; }
#endif
int fcgi_has_env(fcgi_request *req) { (void)req; return 0; }
char* fcgi_getenv(fcgi_request *req, const char* var, int var_len) { (void)req; (void)var; (void)var_len; return NULL; }
char* fcgi_putenv(fcgi_request *req, char* var, int var_len, char* val) { (void)req; (void)var; (void)var_len; (void)val; return NULL; }
char* fcgi_quick_getenv(fcgi_request *req, const char* var, int var_len, unsigned int hash_value) { (void)req; (void)var; (void)var_len; (void)hash_value; return NULL; }
char* fcgi_quick_putenv(fcgi_request *req, char* var, int var_len, unsigned int hash_value, char* val) { (void)req; (void)var; (void)var_len; (void)hash_value; (void)val; return NULL; }
void fcgi_loadenv(fcgi_request *req, fcgi_apply_func load_func, zval *array) { (void)req; (void)load_func; (void)array; }
int fcgi_read(fcgi_request *req, char *str, int len) { (void)req; (void)str; (void)len; return 0; }
int fcgi_write(fcgi_request *req, fcgi_request_type type, const char *str, int len) { (void)req; (void)type; (void)str; (void)len; return 0; }
int fcgi_flush(fcgi_request *req, int end) { (void)req; (void)end; return 0; }
int fcgi_end(fcgi_request *req) { (void)req; return 0; }

/* Process-plat stubs referenced by the CGI lifecycle but unavailable in the
 * browser worker (never called on this path). */
int getdtablesize(void) { return 1024; }
int posix_spawnp(int *pid, const char *path, char *const argv[]) { (void)pid; (void)path; (void)argv; return -1; }
