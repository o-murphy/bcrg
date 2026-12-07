/* minimal math.h for the freestanding wasm build: the functions are imported from JS (module "env") */
#ifndef STUB_MATH_H
#define STUB_MATH_H
#define WASM_IMPORT(n) __attribute__((import_module("env"), import_name(n)))
WASM_IMPORT("sin") double sin(double);
WASM_IMPORT("cos") double cos(double);
WASM_IMPORT("tan") double tan(double);
WASM_IMPORT("asin") double asin(double);
WASM_IMPORT("atan") double atan(double);
WASM_IMPORT("atan2") double atan2(double, double);
#define INFINITY (__builtin_inff())
#endif
