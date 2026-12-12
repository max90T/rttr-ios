/* Force-included into every gl4es source file.
 * Mach-O has no __attribute__((alias)), so gl4es' AliasDecl becomes a forwarding function.
 * gl4es only uses AliasDecl for gl{En,Dis}ableClientStatei(GLenum array, GLuint index);
 * a new use with other parameters fails to compile here instead of silently breaking. */
#ifndef RTTR_IOS_GL4ES_APPLE_ALIAS_H
#define RTTR_IOS_GL4ES_APPLE_ALIAS_H
#define AliasDecl(RET, NAME, DEF, OLD) \
    RET APIENTRY_GL4ES NAME DEF { OLD(array, index); }
#endif
