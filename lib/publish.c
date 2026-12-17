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

CAMLprim value mess_open_regular(value path, value lock) {
    int flags = Bool_val(lock) ? O_RDWR | O_CREAT : O_RDONLY;
    int fd = open(String_val(path), flags | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0600);
    if (fd < 0) uerror("open", path);
    return Val_int(fd);
}
