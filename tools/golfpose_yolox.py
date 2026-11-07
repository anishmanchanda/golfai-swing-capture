"""GolfPose's YOLOX-s golfer and club detector rebuilt in plain PyTorch, inference only. Not used by the app.

Weights: golfpose_detector_2cls_yolox_s.pth from github.com/MingHanLee/GolfPose (models trained on GolfPose may go in
commercial products, with credit). The .pth also holds MMEngine training logs, so it isn't loaded with pickle; run
  data/swingnet/venv/bin/python -I tools/golfpose_yolox.py extract data/golfpose/golfpose_detector_2cls_yolox_s.pth
once to save the weights alone as data/golfpose/yolox_s_2cls_state_dict.pt.

Tested 8 Nov on our iPad clips: golfers found when near the camera, clubs rarely. Club found in 25% of frames of
false clips and 34% of real ones, so it can't filter false clips without fine-tuning on range footage.
"""
import torch
import torchvision
from torch import nn

WEIGHTS = __import__("pathlib").Path(__file__).resolve().parent.parent / "data/golfpose/yolox_s_2cls_state_dict.pt"
CLASSES = ("golfer", "club")


class CM(nn.Module):  # MMCV ConvModule: conv without bias, batch norm, Swish
    def __init__(self, i, o, k=1, s=1):
        super().__init__()
        self.conv = nn.Conv2d(i, o, k, s, k // 2, bias=False)
        self.bn = nn.BatchNorm2d(o, eps=0.001, momentum=0.03)

    def forward(self, x):
        return nn.functional.silu(self.bn(self.conv(x)))


class Bottleneck(nn.Module):
    def __init__(self, c, identity):
        super().__init__()
        self.conv1, self.conv2, self.identity = CM(c, c, 1), CM(c, c, 3), identity

    def forward(self, x):
        y = self.conv2(self.conv1(x))
        return x + y if self.identity else y


class CSP(nn.Module):
    def __init__(self, i, o, n, identity):
        super().__init__()
        m = o // 2
        self.main_conv, self.short_conv, self.final_conv = CM(i, m), CM(i, m), CM(2 * m, o)
        self.blocks = nn.Sequential(*[Bottleneck(m, identity) for _ in range(n)])

    def forward(self, x):
        return self.final_conv(torch.cat([self.blocks(self.main_conv(x)), self.short_conv(x)], 1))


class SPP(nn.Module):
    def __init__(self, i, o):
        super().__init__()
        self.conv1, self.conv2 = CM(i, i // 2), CM(i // 2 * 4, o)
        self.pools = nn.ModuleList(nn.MaxPool2d(k, 1, k // 2) for k in (5, 9, 13))

    def forward(self, x):
        x = self.conv1(x)
        return self.conv2(torch.cat([x] + [p(x) for p in self.pools], 1))


class Stem(nn.Module):  # Focus: space to depth, then a conv
    def __init__(self):
        super().__init__()
        self.conv = CM(12, 32, 3)

    def forward(self, x):
        return self.conv(torch.cat([x[..., ::2, ::2], x[..., 1::2, ::2], x[..., ::2, 1::2], x[..., 1::2, 1::2]], 1))


class Backbone(nn.Module):
    def __init__(self):
        super().__init__()
        self.stem = Stem()
        self.stage1 = nn.Sequential(CM(32, 64, 3, 2), CSP(64, 64, 1, True))
        self.stage2 = nn.Sequential(CM(64, 128, 3, 2), CSP(128, 128, 3, True))
        self.stage3 = nn.Sequential(CM(128, 256, 3, 2), CSP(256, 256, 3, True))
        self.stage4 = nn.Sequential(CM(256, 512, 3, 2), SPP(512, 512), CSP(512, 512, 1, False))

    def forward(self, x):
        x = self.stage1(self.stem(x))
        c3 = self.stage2(x)
        c4 = self.stage3(c3)
        return c3, c4, self.stage4(c4)


class Neck(nn.Module):  # YOLOXPAFPN
    def __init__(self):
        super().__init__()
        self.reduce_layers = nn.ModuleList([CM(512, 256), CM(256, 128)])
        self.top_down_blocks = nn.ModuleList([CSP(512, 256, 1, False), CSP(256, 128, 1, False)])
        self.downsamples = nn.ModuleList([CM(128, 128, 3, 2), CM(256, 256, 3, 2)])
        self.bottom_up_blocks = nn.ModuleList([CSP(256, 256, 1, False), CSP(512, 512, 1, False)])
        self.out_convs = nn.ModuleList([CM(128, 128), CM(256, 128), CM(512, 128)])

    def forward(self, feats):
        inner = [feats[-1]]
        for idx in (2, 1):
            high = self.reduce_layers[2 - idx](inner[0])
            inner[0] = high
            up = nn.functional.interpolate(high, scale_factor=2, mode="nearest")
            inner.insert(0, self.top_down_blocks[2 - idx](torch.cat([up, feats[idx - 1]], 1)))
        outs = [inner[0]]
        for idx in range(2):
            outs.append(self.bottom_up_blocks[idx](torch.cat([self.downsamples[idx](outs[-1]), inner[idx + 1]], 1)))
        return [conv(o) for conv, o in zip(self.out_convs, outs)]


class Head(nn.Module):
    def __init__(self):
        super().__init__()
        self.multi_level_cls_convs = nn.ModuleList(nn.Sequential(CM(128, 128, 3), CM(128, 128, 3)) for _ in range(3))
        self.multi_level_reg_convs = nn.ModuleList(nn.Sequential(CM(128, 128, 3), CM(128, 128, 3)) for _ in range(3))
        self.multi_level_conv_cls = nn.ModuleList(nn.Conv2d(128, 2, 1) for _ in range(3))
        self.multi_level_conv_reg = nn.ModuleList(nn.Conv2d(128, 4, 1) for _ in range(3))
        self.multi_level_conv_obj = nn.ModuleList(nn.Conv2d(128, 1, 1) for _ in range(3))

    def forward(self, feats):
        out = []
        for i, (f, stride) in enumerate(zip(feats, (8, 16, 32))):
            c, r = self.multi_level_cls_convs[i](f), self.multi_level_reg_convs[i](f)
            cls, reg, obj = self.multi_level_conv_cls[i](c), self.multi_level_conv_reg[i](r), self.multi_level_conv_obj[i](r)
            n, _, h, w = reg.shape
            ys, xs = torch.meshgrid(torch.arange(h), torch.arange(w), indexing="ij")
            grid = torch.stack([xs, ys], -1).reshape(1, -1, 2).float().to(reg.device) * stride
            reg = reg.permute(0, 2, 3, 1).reshape(n, -1, 4)
            xy = reg[..., :2] * stride + grid
            wh = reg[..., 2:].exp() * stride
            boxes = torch.cat([xy - wh / 2, xy + wh / 2], -1)
            scores = cls.permute(0, 2, 3, 1).reshape(n, -1, 2).sigmoid() * obj.permute(0, 2, 3, 1).reshape(n, -1, 1).sigmoid()
            out.append((boxes, scores))
        return torch.cat([b for b, _ in out], 1), torch.cat([s for _, s in out], 1)


class YOLOX(nn.Module):
    def __init__(self):
        super().__init__()
        self.backbone, self.neck, self.bbox_head = Backbone(), Neck(), Head()

    def forward(self, x):
        return self.bbox_head(self.neck(self.backbone(x)))


def load(device="cpu"):
    model = YOLOX()
    state = torch.load(WEIGHTS, map_location="cpu", weights_only=True)
    missing, unexpected = model.load_state_dict({k: v for k, v in state.items() if not k.startswith("data_preprocessor")}, strict=False)
    assert not missing and not unexpected, (missing, unexpected)
    return model.to(device).eval()


def detect(model, bgr, device="cpu", size=640, score=0.3):
    """Boxes in the frame's pixels: [(class, score, x1, y1, x2, y2)]. Input is a BGR uint8 frame, as MMDetection's YOLOX expects."""
    import cv2
    import numpy as np
    h, w = bgr.shape[:2]
    scale = min(size / h, size / w)
    img = cv2.resize(bgr, (round(w * scale), round(h * scale)))
    pad = np.full((size, size, 3), 114, np.uint8)
    pad[:img.shape[0], :img.shape[1]] = img
    x = torch.from_numpy(pad).permute(2, 0, 1)[None].float().to(device)
    with torch.no_grad():
        boxes, scores = model(x)
    boxes, scores = boxes[0].cpu(), scores[0].cpu()
    best, cls = scores.max(1)
    keep = best > score
    boxes, best, cls = boxes[keep], best[keep], cls[keep]
    keep = torchvision.ops.batched_nms(boxes, best, cls, 0.65)
    return [(CLASSES[int(cls[i])], float(best[i]), *(boxes[i] / scale).tolist()) for i in keep]


def extract(pth):
    """Reads only tensors from an MMEngine checkpoint; every other object becomes an empty stand-in, so no code runs."""
    import collections
    import pickle
    import zipfile
    dtypes = {"FloatStorage": torch.float32, "DoubleStorage": torch.float64, "HalfStorage": torch.float16,
              "LongStorage": torch.int64, "IntStorage": torch.int32, "BoolStorage": torch.bool, "ByteStorage": torch.uint8}

    class Stub:
        def __init__(self, *a, **k): pass
        def __setstate__(self, s): pass
        def __call__(self, *a, **k): return Stub()
        def __getattr__(self, n): return Stub()

    archive = zipfile.ZipFile(pth)
    root = archive.namelist()[0].split("/")[0]

    class Reader(pickle.Unpickler):
        def find_class(self, module, name):
            if (module, name) == ("collections", "OrderedDict"):
                return collections.OrderedDict
            if (module, name) == ("torch._utils", "_rebuild_tensor_v2"):
                return torch._utils._rebuild_tensor_v2
            return name if module == "torch" and name in dtypes else Stub

        def persistent_load(self, pid):
            _, kind, key, _, _ = pid
            dtype = dtypes.get(kind, torch.float32)
            raw = bytearray(archive.read(f"{root}/data/{key}"))
            data = torch.frombuffer(raw, dtype=dtype) if raw else torch.empty(0, dtype=dtype)
            return torch.storage.TypedStorage(wrap_storage=data.untyped_storage(), dtype=dtype, _internal=True)

    state = Reader(archive.open(f"{root}/data.pkl")).load()["state_dict"]
    torch.save(dict(state), WEIGHTS)
    print(f"saved {len(state)} tensors to {WEIGHTS}")


if __name__ == "__main__":
    import sys
    if sys.argv[1:2] == ["extract"]:
        extract(sys.argv[2])
