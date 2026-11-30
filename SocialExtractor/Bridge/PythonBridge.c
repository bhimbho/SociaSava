#include <Python/Python.h>
#include <stdlib.h>
#include <string.h>

#include "PythonBridge.h"

static int started = 0;

const char *se_python_start(const char *home, const char *const *paths, int path_count) {
    if (started) {
        return NULL;
    }

    PyPreConfig preconfig;
    PyPreConfig_InitIsolatedConfig(&preconfig);
    preconfig.utf8_mode = 1;
    PyStatus status = Py_PreInitialize(&preconfig);
    if (PyStatus_Exception(status)) {
        return "Couldn't prepare Python.";
    }

    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    // The signed app bundle is read-only, and the app owns signal handling.
    config.write_bytecode = 0;
    config.buffered_stdio = 0;
    config.install_signal_handlers = 0;

    status = PyConfig_SetBytesString(&config, &config.home, home);
    if (PyStatus_Exception(status)) {
        PyConfig_Clear(&config);
        return "Couldn't set the Python home.";
    }
    status = PyConfig_Read(&config);
    if (PyStatus_Exception(status)) {
        PyConfig_Clear(&config);
        return "Couldn't read the Python config.";
    }

    status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) {
        return "Couldn't start Python.";
    }

    // Added after startup: setting module_search_paths up front would replace the stdlib path.
    PyObject *sys_path = PySys_GetObject("path");  // borrowed
    for (int i = 0; sys_path && i < path_count; i++) {
        PyObject *path = PyUnicode_FromString(paths[i]);
        if (!path || PyList_Insert(sys_path, i, path) != 0) {
            Py_XDECREF(path);
            PyErr_Print();
            return "Couldn't set the Python path.";
        }
        Py_DECREF(path);
    }

    // Release the GIL so any thread can call in through se_python_call.
    PyEval_SaveThread();
    started = 1;
    return NULL;
}

char *se_python_call(const char *module, const char *function, const char *const *args, int arg_count) {
    if (!started) {
        return NULL;
    }

    PyGILState_STATE gil = PyGILState_Ensure();
    char *output = NULL;

    PyObject *mod = PyImport_ImportModule(module);
    PyObject *fn = mod ? PyObject_GetAttrString(mod, function) : NULL;
    PyObject *argv = fn ? PyTuple_New(arg_count) : NULL;
    if (argv) {
        for (int i = 0; i < arg_count; i++) {
            PyObject *value = args[i] ? PyUnicode_FromString(args[i]) : Py_NewRef(Py_None);
            PyTuple_SET_ITEM(argv, i, value ? value : Py_NewRef(Py_None));
        }
        PyObject *result = PyObject_CallObject(fn, argv);
        if (result && PyUnicode_Check(result)) {
            const char *utf8 = PyUnicode_AsUTF8(result);
            if (utf8) {
                output = strdup(utf8);
            }
        }
        Py_XDECREF(result);
    }
    Py_XDECREF(argv);
    Py_XDECREF(fn);
    Py_XDECREF(mod);

    if (PyErr_Occurred()) {
        PyErr_Print();
    }
    PyGILState_Release(gil);
    return output;
}
