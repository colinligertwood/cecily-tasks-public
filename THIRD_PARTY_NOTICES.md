# Third-party notices

The notes editor, `CecilyTasks/Editor/editor.js`, is built from `Editor/` by `npm run build` and bundles the packages below, each under the MIT licence that follows the list. The list is the packages esbuild puts in the bundle; the versions are those in `Editor/package-lock.json`.

| Package | Version | Copyright |
| --- | --- | --- |
| `@codemirror/autocomplete` | 6.20.4 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/commands` | 6.11.1 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/lang-css` | 6.3.1 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/lang-html` | 6.4.12 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/lang-javascript` | 6.2.5 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/lang-markdown` | 6.5.2 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/language` | 6.13.1 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/lint` | 6.9.7 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/search` | 6.7.2 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/state` | 6.7.6 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/streamparser` | 6.0.0 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@codemirror/view` | 6.43.15 | Copyright (C) 2018-2021 by Marijn Haverbeke and others |
| `@lezer/common` | 1.5.4 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `@lezer/css` | 1.3.9 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `@lezer/highlight` | 1.2.5 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `@lezer/html` | 1.3.13 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `@lezer/javascript` | 1.5.6 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `@lezer/lr` | 1.4.11 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `@lezer/markdown` | 1.8.1 | Copyright (C) 2020 by Marijn Haverbeke and others |
| `@lezer/yaml` | 1.0.4 | Copyright (C) 2024 by Marijn Haverbeke and others |
| `@marijn/find-cluster-break` | 1.0.4 | Copyright (C) 2024 by Marijn Haverbeke |
| `crelt` | 1.0.7 | Copyright (C) 2020 by Marijn Haverbeke |
| `style-mod` | 4.1.4 | Copyright (C) 2018 by Marijn Haverbeke and others |
| `w3c-keyname` | 2.2.8 | Copyright (C) 2016 by Marijn Haverbeke and others |
| `@prosemark/core` | 0.0.11 | Copyright (C) 2025 by J. Simon Richard |
| `node-emoji` | 2.2.0 | Copyright (c) 2014-2023 Daniel Bugl |
| `emojilib` | 2.4.0 | Copyright (c) 2014 Mu-An Chiou |
| `@sindresorhus/is` | 4.6.0 | Copyright (c) Sindre Sorhus (https://sindresorhus.com) |
| `skin-tone` | 2.0.0 | Copyright (c) Sindre Sorhus (sindresorhus.com) |
| `char-regex` | 1.0.2 | Copyright (c) 2019 Richie Bendall |
| `unicode-emoji-modifier-base` | 1.0.0 | Copyright Mathias Bynens (https://mathiasbynens.be/) |

The iPhone app draws notes with the Swift packages below, which Xcode fetches; the versions are those in `CecilyTasks.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`. MarkdownUI and NetworkImage are under the MIT licence that follows; swift-cmark is under the licences at the end.

| Package | Version | Copyright |
| --- | --- | --- |
| `swift-markdown-ui` (MarkdownUI) | 2.4.1 | Copyright (c) 2020 Guillermo Gonzalez |
| `NetworkImage` | 6.0.1 | Copyright (c) 2020 Guille Gonzalez |
| `swift-cmark` (cmark-gfm) | 0.9.0 | Copyright (c) 2014, John MacFarlane, and others below |

## MIT licence

Each package above but swift-cmark is licensed as follows, with its own copyright line in place of the one shown.

```
Copyright (c) <year> <copyright holders>

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

## swift-cmark

swift-cmark's `COPYING`, as it is in the package:

```
Copyright (c) 2014, John MacFarlane

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.

    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

-----

houdini.h, houdini_href_e.c, houdini_html_e.c, houdini_html_u.c

derive from https://github.com/vmg/houdini (with some modifications)

Copyright (C) 2012 Vicent Martí

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

-----

buffer.h, buffer.c, chunk.h

are derived from code (C) 2012 Github, Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

-----

utf8.c and utf8.c

are derived from utf8proc
(<http://www.public-software-group.org/utf8proc>),
(C) 2009 Public Software Group e. V., Berlin, Germany.

Permission is hereby granted, free of charge, to any person obtaining a
copy of this software and associated documentation files (the "Software"),
to deal in the Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, sublicense,
and/or sell copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.

-----

The normalization code in normalize.py was derived from the
markdowntest project, Copyright 2013 Karl Dubost:

The MIT License (MIT)

Copyright (c) 2013 Karl Dubost

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

-----

The CommonMark spec (test/spec.txt) is

Copyright (C) 2014-15 John MacFarlane

Released under the Creative Commons CC-BY-SA 4.0 license:
<http://creativecommons.org/licenses/by-sa/4.0/>.

-----

The test software in test/ is

Copyright (c) 2014, John MacFarlane

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.

    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
