# Gaviero for Windows (experimental)

A read-only desktop viewer for your Kubernetes cluster. This is the compiled version: nothing to install.

1. Unzip the whole folder wherever you like and keep its files together.
2. Open `gaviero.exe`.

The program is not signed, so Windows may say that it protected your PC. Check that the SHA-256 of the zip is the one in
the release, then choose **More info** and **Run anyway**. Your company may block unsigned programs.

You need 64-bit Windows 10 or 11, a PC with AVX2 (Intel from 2013 on, or AMD Ryzen) and `kubectl` in your `PATH`:
`winget install Kubernetes.kubectl`.

Gaviero uses the current context of your `kubectl` and only reads. Its history is in `%LOCALAPPDATA%\gaviero`. To remove
Gaviero, delete that folder and this one.

So far it has only been tested on GitHub's Windows machines, with an invented cluster. Source code, screenshots and
issues: https://github.com/ojwow/gaviero

Licenses: Gaviero is MIT (`LICENSE`). The fonts are in `NOTICE`, and what is compiled into the program, in `licenses`.
