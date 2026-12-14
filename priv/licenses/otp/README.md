# Code vendored inside the Erlang runtime

Copied verbatim from https://github.com/erlang/otp at the tag in `OTP_VERSION`,
so that building needs no network. `mix licenses.third_party` prints every
directory here.

Each directory holds OTP's `vendor.info` and the component's license text.
The `*-header.txt` files are the opening comment of the named source file, for
terms found only there. Where a component is dual licensed, the permissive one
is taken (ryu: BSL-1.0, zstd: BSD-3-Clause).

When `.tool-versions` moves to another Erlang/OTP, copy the files again from
that tag, check for new `vendor.info` files under `erts/` and the bundled
applications, and update `OTP_VERSION`. A test fails until you do.

Left out on purpose, as the app does not contain them: autoconf (build
scripts), common_test, wx and the test suites.
