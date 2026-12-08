default: quick-test

# Maki runs plugins on LuaJIT, so the tests do too.
quick-test:
    #!/bin/sh
    set -e
    for spec in tests/*_spec.lua; do
        luajit "$spec"
    done
