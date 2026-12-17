(workspace
  (format 1)
  (name "SaeOS")

  (project "system"
    (path "src")
    (remote "https://example.org/saeos/system.git")
    (branch "main"))

  (project "ratconf"
    (parent "system")
    (path "src/tools/ratconf")
    (remote "https://example.org/saeos/ratconf.git")
    (tag "v0.1.0"))

  (project "libsaeos"
    (parent "system")
    (path "src/userspace/libsaeos")
    (remote "https://example.org/saeos/libsaeos.git")
    (branch "main")))
