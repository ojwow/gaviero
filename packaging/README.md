# Gaviero for Linux

A read-only desktop viewer for your Kubernetes cluster. This is the compiled version: nothing to build.

```sh
./install.sh --check      # only checks what is missing
./install.sh              # installs it for your user, without sudo
./install.sh --uninstall  # removes it
```

You need a 64-bit PC with AVX2 (Intel from 2013 on, or AMD Ryzen), a graphics card with Vulkan, glibc 2.38 or newer
(Ubuntu 24.04, Debian 13, Fedora 39, or any current rolling distribution) and `kubectl`.

Gaviero uses the current context of your `kubectl` and only reads. Source code, screenshots and issues:
https://github.com/ojwow/gaviero

Licenses: Gaviero is MIT (`LICENSE`). The fonts are in `NOTICE`, and what is compiled into the program, in `licenses/`.
