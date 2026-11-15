#!/usr/bin/env python3
"""GolfDB test split (P5), the Colab half: pose for our rule, and SwingNet's own score on the same clips.

Runs on Colab, never on the Mac (videos and pose are heavy). Needs in the working directory: golfDB.pkl, the
GolfDB repo's model.py / MobileNetV2.py / util.py, swingnet_1800.pth.tar and pose_landmarker_lite.task (the
app's own model file).

  python golfdb_colab.py            -> out/<id>.landmarks.csv, out/swingnet.json, out/videos.json, out/check/*.jpg

Frame numbers follow GolfDB's preprocess_videos.py: counted from 1 as frames are read. Each pose row's t_ms is
(count - 1) * 1000 / fps, so count = round(t_ms * fps / 1000) + 1 on the way back.
Pose sees only the annotation's bbox, which stands in for the hitting area the user marks on the phone.
Each clip keeps 3 s before GolfDB's first frame and 2 s after its last, because the rule needs still hands
before address, as a phone filming a range would see.
"""
import json
import os
import subprocess

import cv2
import numpy as np
import pandas as pd

PRE_S, POST_S = 3.0, 2.0
JOINTS = [15, 16, 11, 12, 23, 24]  # lw rw ls rs lh rh, the column order of tools/extract_pose.py
BODY = [11, 12, 23, 24]
OUT = "out"
CHECK_IDS = set()


def download(yt):
    path = f"videos/{yt}.mp4"
    if not os.path.exists(path):
        try:
            subprocess.run(["yt-dlp", "-q", "--no-warnings", "-f",
                            # GolfDB's frame numbers are for ~30 fps copies (top to impact is ~7 frames, 233 ms);
                            # a 60 fps download doubles every frame number, so prefer a 30 fps rendition
                            "bv*[fps<=31][height<=720][ext=mp4]/b[fps<=31][height<=720]/bv*[fps<=31]",
                            "--remux-video", "mp4", "-o", path, f"https://www.youtube.com/watch?v={yt}"], timeout=600)
        except subprocess.TimeoutExpired:
            pass
    return path if os.path.exists(path) else None


def pose_pass(path, annos, new_landmarker):
    """One sequential read of the video; every annotation whose padded window holds the frame gets pose on its bbox."""
    import mediapipe as mp
    cap = cv2.VideoCapture(path)
    fps, W, H = cap.get(cv2.CAP_PROP_FPS), int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    jobs = []
    for a in annos:
        ev = a["events"]
        lo, hi = max(1, int(ev[0] - PRE_S * fps)), int(ev[-1] + POST_S * fps)
        x, y, w, h = a["bbox"]
        out = open(f"{OUT}/{a['id']}.landmarks.csv", "w")
        out.write(f"# video=golfdb_{a['id']}\n# fps={fps}\n# duration_ms={int(hi * 1000 / fps)}\n")
        out.write("t_ms,lwx,lwy,rwx,rwy,lsx,lsy,rsx,rsy,lhx,lhy,rhx,rhy\n")
        check = {int(ev[1]): "address", int(ev[6]): "impact"} if a["id"] in CHECK_IDS else {}
        jobs.append(dict(a=a, lo=lo, hi=hi, roi=(int(x * W), int(y * H), int(w * W), int(h * H)), out=out,
                         lm=new_landmarker(), check=check))
    count, last = 0, max(j["hi"] for j in jobs)
    while count < last:
        ok, frame = cap.read()
        if not ok:
            break
        count += 1
        t = int(round((count - 1) * 1000 / fps))
        for j in jobs:
            if not (j["lo"] <= count <= j["hi"]):
                continue
            rx, ry, rw, rh = j["roi"]
            crop = frame[ry:ry + rh, rx:rx + rw]
            if count in j["check"]:
                cv2.imwrite(f"{OUT}/check/{j['a']['id']}_{j['check'][count]}_{count}.jpg", crop)
            img = mp.Image(image_format=mp.ImageFormat.SRGB, data=np.ascontiguousarray(cv2.cvtColor(crop, cv2.COLOR_BGR2RGB)))
            found = j["lm"].detect_for_video(img, t).pose_landmarks
            p = found[0] if found else None
            if p is None or any(p[i].visibility < 0.5 for i in BODY):
                j["out"].write(f"{t}" + ",," * 6 + "\n")
            else:
                j["out"].write(f"{t}," + ",".join(f"{rx + p[i].x * rw:.2f},{ry + p[i].y * rh:.2f}" for i in JOINTS) + "\n")
    cap.release()
    for j in jobs:
        j["out"].close()
        j["lm"].close()
    return fps, count


def swingnet(path, annos, model, torch):
    """GolfDB's own preprocessing and scoring (preprocess_videos.py, eval.py, util.correct_preds) on these clips."""
    import torch.nn.functional as F
    from util import correct_preds
    res = {}
    for a in annos:
        cap = cv2.VideoCapture(path)
        W, H = cap.get(cv2.CAP_PROP_FRAME_WIDTH), cap.get(cv2.CAP_PROP_FRAME_HEIGHT)
        bx, by, bw, bh = a["bbox"]
        x, y, w, h = int(W * bx), int(H * by), int(W * bw), int(H * bh)
        ev = a["events"]
        frames, count = [], 0
        ok, img = cap.read()
        while ok:
            count += 1
            if ev[0] <= count <= ev[-1]:
                crop = img[y:y + h, x:x + w]
                r = 160 / max(crop.shape[:2])
                ns = (int(crop.shape[1] * r), int(crop.shape[0] * r))
                rs = cv2.resize(crop, ns)
                dw, dh = 160 - ns[0], 160 - ns[1]
                b = cv2.copyMakeBorder(rs, dh // 2, dh - dh // 2, dw // 2, dw - dw // 2, cv2.BORDER_CONSTANT,
                                       value=[0.406 * 255, 0.456 * 255, 0.485 * 255])
                frames.append(cv2.cvtColor(b, cv2.COLOR_BGR2RGB))
            if count > ev[-1]:
                break
            ok, img = cap.read()
        cap.release()
        if len(frames) <= ev[-2] - ev[0]:  # video shorter than its labels: can't score
            res[a["id"]] = None
            continue
        x_ = torch.from_numpy(np.stack(frames).transpose(0, 3, 1, 2)).float().div(255)
        mean = torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1)
        std = torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1)
        x_ = ((x_ - mean) / std).unsqueeze(0).cuda()
        labels = np.full(len(frames), 8)
        for k, e in enumerate(ev[1:-1]):
            labels[e - ev[0]] = k
        probs = []
        with torch.no_grad():
            for s in range(0, x_.shape[1], 64):
                probs.append(F.softmax(model(x_[:, s:s + 64]), dim=1).cpu().numpy())
        _, preds, deltas, tol, c = correct_preds(np.concatenate(probs), labels)
        res[a["id"]] = dict(correct=c.tolist(), deltas=deltas.tolist(), tol=int(tol))
    return res


if __name__ == "__main__":
    os.makedirs(f"{OUT}/check", exist_ok=True)
    os.makedirs("videos", exist_ok=True)
    df = pd.read_pickle("golfDB.pkl")
    test = df[df.split == 1]
    CHECK_IDS.update(test[test.slow == 0].id.head(3).tolist())
    import torch
    from mediapipe.tasks.python import BaseOptions
    from mediapipe.tasks.python.vision import PoseLandmarker, PoseLandmarkerOptions, RunningMode
    from model import EventDetector
    opts = PoseLandmarkerOptions(base_options=BaseOptions(model_asset_path="pose_landmarker_lite.task"),
                                 running_mode=RunningMode.VIDEO)
    model = EventDetector(pretrain=False, width_mult=1., lstm_layers=1, lstm_hidden=256, bidirectional=True, dropout=False)
    model.load_state_dict(torch.load("swingnet_1800.pth.tar", map_location="cpu")["model_state_dict"])
    model.cuda().eval()
    videos = json.load(open(f"{OUT}/videos.json")) if os.path.exists(f"{OUT}/videos.json") else {}
    sn = json.load(open(f"{OUT}/swingnet.json")) if os.path.exists(f"{OUT}/swingnet.json") else {}
    for n, (yt, g) in enumerate(test.groupby("youtube_id")):
        if yt in videos:
            continue
        annos = [dict(id=int(r.id), events=[int(e) for e in r.events], bbox=[float(b) for b in r.bbox]) for r in g.itertuples()]
        path = download(yt)
        fps0 = cv2.VideoCapture(path).get(cv2.CAP_PROP_FPS) if path else 0
        if path is None:
            videos[yt] = dict(ok=False, why="download failed", ids=[a["id"] for a in annos])
        elif fps0 > 31:
            videos[yt] = dict(ok=False, why=f"no 30 fps copy ({fps0:.2f} fps)", ids=[a["id"] for a in annos])
            os.remove(path)
        else:
            fps, frames = pose_pass(path, annos, lambda: PoseLandmarker.create_from_options(opts))
            sn.update({str(k): v for k, v in swingnet(path, annos, model, torch).items()})
            videos[yt] = dict(ok=True, fps=fps, frames=frames, ids=[a["id"] for a in annos])
            os.remove(path)
        json.dump(videos, open(f"{OUT}/videos.json", "w"))
        json.dump(sn, open(f"{OUT}/swingnet.json", "w"))
        print(n + 1, yt, videos[yt].get("ok"), flush=True)
    print("DONE", sum(v["ok"] for v in videos.values()), "of", len(videos), flush=True)
