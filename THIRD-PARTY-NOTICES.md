# Third-party notices

PlateTrail uses no third-party code or services when it runs. It ships one model that was not trained here.

## PlateReader (fast-plate-ocr)

`App/PlateTrail/PlateReader.mlmodel` is the `cct-s-v2-global` model of [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr) by ankandrew, converted from ONNX to Core ML without retraining (`Training/third-party/convert-plate-reader.py`).

- The project's code is under the MIT License, reproduced below.
- The project has no separate licence file for the model weights. Its author has stated in the project's issue tracker that "code and weights are MIT" and that the weights may be used commercially (issues 98 and 99, October 2026). The weights are redistributed here on that statement.
- The training data is described by the author only as a custom dataset with synthetic plates; its sources are not published.

```
MIT License

Copyright (c) 2024 ankandrew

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
```
