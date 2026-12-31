# Third-party notices

vmarkdown vendors and links the md4c 0.6.0 Markdown parser and HTML renderer from
upstream tag `v0.6.0` (`7fc1815`).

## md4c

Copyright © 2016-2026 Martin Mitáš

md4c is distributed under the MIT License. Its complete license text is
available in [`thirdparty/md4c/LICENSE.md`](thirdparty/md4c/LICENSE.md) in the
source tree and is reproduced below for binary distributions.

> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the “Software”), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in
> all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.

## Intelligent Document Workbench

The macOS document helper embeds VJSX with QuickJS and runs a bundled
JavaScript module built from @earendil-works/pi-durable, pi-ai, pi-schema
and chord 1.6.1 (MIT). Package versions and integrity hashes are in
desktop/agent/package-lock.json. No model weights are distributed.

### MathJax

The macOS chat renderer bundles MathJax 3.2.2 (mathjax-full), Copyright MathJax
Consortium, under Apache License 2.0. The offline bundle selects the TeX base
and AMS packages and SVG output. See Resources/MathJax-LICENSE in the application
and https://github.com/mathjax/MathJax-src.
