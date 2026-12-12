/* Force-included into Lua's loslib.c: system() is unavailable on iOS. */
#include <stdlib.h>
#define system(cmd) ((void)(cmd), -1)
