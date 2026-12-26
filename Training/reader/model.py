"""The plate reader as a PyTorch module, from the published ONNX file, and back to Core ML."""
import os
import numpy as np, onnx, torch
from onnx2torch import convert

ONNX = os.path.expanduser('~/.cache/fast-plate-ocr/cct-s-v2-global-model/cct_s_v2_global.onnx')


class Reader(torch.nn.Module):
    """Takes N x 3 x 64 x 128, 0...255; gives N x 10 x 37 probabilities and the region."""

    def __init__(self, batch=None):
        super().__init__()
        m = onnx.load(ONNX)
        if batch:
            for t in list(m.graph.input) + list(m.graph.output):
                t.type.tensor_type.shape.dim[0].dim_value = batch
        self.net = convert(m)
        # The converter makes parameters of the convolutions only; the transformer's weights arrive as constants.
        store = self.net.initializers
        for name, value in list(store.named_buffers(recurse=False)):
            if value.is_floating_point() and value.dim() >= 1 and value.numel() > 1:
                delattr(store, name)
                store.register_parameter(name, torch.nn.Parameter(value.clone()))

    def stem(self):
        """The convolutions, which see edges and strokes: kept as they are."""
        return [p for n, p in self.named_parameters() if 'conv_stem' in n or 'patch_extractor' in n]

    def forward(self, image):
        plate, region = self.net(image.permute(0, 2, 3, 1))
        return plate, region


def to_coreml(state, path, note):
    import coremltools as ct
    net = Reader(batch=1)
    net.load_state_dict(state)
    net.eval()
    x = torch.randint(0, 256, (1, 3, 64, 128)).float()
    traced = torch.jit.trace(net, x, strict=False)
    ml = ct.convert(traced, inputs=[ct.ImageType(name='image', shape=(1, 3, 64, 128), color_layout=ct.colorlayout.RGB)],
                    outputs=[ct.TensorType(name='plate'), ct.TensorType(name='region')], convert_to='neuralnetwork')
    ml.author = 'ankandrew (fast-plate-ocr), trained further for PlateTrail'
    ml.license = 'MIT'
    ml.short_description = note
    ml.save(path)
