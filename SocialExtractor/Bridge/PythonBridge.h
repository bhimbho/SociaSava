#ifndef PythonBridge_h
#define PythonBridge_h

/// Starts the embedded interpreter. `paths` are put at the front of sys.path, in order.
/// Returns NULL on success, or a static error message. Safe to call more than once.
const char *se_python_start(const char *home, const char *const *paths, int path_count);

/// Calls `module.function(*args)`; NULL args become None. The function must return a str.
/// Returns a malloc'd UTF-8 string the caller frees, or NULL if Python raised.
char *se_python_call(const char *module, const char *function, const char *const *args, int arg_count);

#endif
