#define _GNU_SOURCE
#include <stdio.h>
#include <fcntl.h>
#include <caml/mlvalues.h>
#include <caml/unixsupport.h>

CAMLprim value mess_publish(value from, value to) {
    if (renameat2(AT_FDCWD, String_val(from), AT_FDCWD, String_val(to),
                  RENAME_NOREPLACE) < 0)
        uerror("renameat2", to);
    return Val_unit;
}
