(workspace (format 1) (name "OS")
  (project "a" (path "a") (remote "https://example.org/x") (branch "main"))
  (project "b" (path "a/b") (remote "https://example.org/x") (branch "main") (parent "a")))
