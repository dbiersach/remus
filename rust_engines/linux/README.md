# Optional native Linux engines

Remus5 through Remus8 have independent Linux source trees and x86-64 ELF executables in
this folder. The workshop platform is Windows. The Windows sources, executables, and
guides live separately one directory above.

Build on x86-64 Linux with Rust and a C build toolchain:

```bash
bash utils/linux/build_linux_engines.sh
```

Run this command from the repository root. Each Linux folder is also a standalone Cargo
project. The supplied executables target glibc 2.28 or later. These are ordinary release
builds; Windows speed and Elo measurements do not establish Linux performance. Validate
the executables on a native Linux system before use.

Remus6 through Remus8 allocate aligned, zero-filled table memory with Rust's
allocator. There are no Windows API calls or conditional platform branches.
The chess algorithms match the corresponding Windows versions. Maintain
algorithm changes in both source trees.

Follow the [installation instructions](../../README.md#setup) and run
`bash utils/linux/install.sh` from the repository root. It runs `uv sync`,
installs VS Code extensions, checks the supplied Linux executables, builds
missing engines, and registers all eight engines with Lucas Chess.
Use `bash utils/linux/install.sh --help` for custom paths. Reserve
`setup_student.sh` for disposable classroom clones. It also deletes local
Python engine code, Git metadata, and both student setup scripts.
