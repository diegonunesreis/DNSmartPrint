Go-ZPL (github.com/StirlingMarketingGroup/go-zpl)

Included as a locally built macOS arm64 shared library (`DNSmartPrint/Resources/libzpl.dylib`). Version 0.2.1.

MIT License

Copyright (c) 2025 Stirling Marketing Group

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

Local renderer modification

The bundled renderer adds the internal ZPL font identifier `Z` for the
application's optional lighter text style. It uses the Go Regular font from
`golang.org/x/image/font/gofont/goregular` (Go Authors, copyright 2016).
The source patch against go-zpl v0.2.1 is in `patches/go-zpl-fontZ.patch`.

Go Regular is distributed under the BSD 3-Clause License. Copyright 2009 The
Go Authors. Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the source copyright notice, license
conditions and disclaimer are retained, and the binary copyright notice,
license conditions and disclaimer are reproduced in the documentation and/or
other materials provided with the distribution. Neither the name of Google
LLC nor the names of its contributors may be used to endorse or promote
products derived from this software without specific prior written permission.
The software is provided "AS IS", without express or implied warranties or
liability for any damages arising from its use.
