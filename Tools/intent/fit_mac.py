"""Adapt the bundled encoder with a public replay buffer and frozen teacher."""

import copy

import torch
from fit_public import encode, measure
from public_data import CACHE, fetch
from torch.nn import functional as F
from train import SCHEMA, TARGETS, WIDTHS, Intent, prepare, scores


@torch.no_grad()
def assess(net, dev, mac, device):
    general = measure(net, dev, device)
    x, m, y = mac
    pred = torch.cat(
        [
            scores(net(a.to(device), b.to(device)).cpu()).argmax(1)
            for a, b in zip(x.split(64), m.split(64))
        ]
    )
    ok = pred == y
    act = list(SCHEMA).index("act")
    acts = y == act
    print(
        general,
        "Mac",
        int(ok[acts].sum()),
        "contrast",
        int(ok[~acts].sum()),
        "false action predictions",
        int(((pred == act) & ~acts).sum()),
    )
    return general, int(ok.sum())


def train():
    torch.manual_seed(445)
    torch.set_num_threads(5)
    prepare()
    fetch(True)
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    net = Intent(CACHE / "google")
    net.load_state_dict(torch.load(CACHE / "full-google.pt", weights_only=True))
    net.to(device)
    teacher = copy.deepcopy(net).eval().requires_grad_(False)
    dev, mac = encode("validation"), encode("mac-dev")
    baseline, best = assess(net, dev, mac, device)
    best = best / len(mac[0]) + baseline["macro"]
    old = encode("mixed")
    new = encode("mac-train")
    opt = torch.optim.AdamW(net.parameters(), lr=6e-6)
    selected = None
    for epoch in range(3):
        net.train()
        replay = torch.multinomial(
            torch.bincount(old[2])[old[2]].float().reciprocal(),
            len(new[0]) * 2,
            replacement=True,
        )
        for i, idx in enumerate(torch.randperm(len(new[0])).split(32)):
            sel = replay[i * 64 : i * 64 + 64]
            x, m, y = [torch.cat((a[sel], b[idx])) for a, b in zip(old, new)]
            x, m = x.to(device), m.to(device)
            z = net(x, m)
            ref = teacher(x[: len(sel)], m[: len(sel)])
            loss = sum(
                F.cross_entropy(head, TARGETS[y, j].to(device))
                + 12
                * F.kl_div(
                    F.log_softmax(head[: len(sel)] / 2, dim=1),
                    F.softmax(orig / 2, dim=1),
                    reduction="batchmean",
                )
                for j, (head, orig) in enumerate(
                    zip(z.split(WIDTHS, 1), ref.split(WIDTHS, 1))
                )
            )
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(net.parameters(), 1)
            opt.step()
        metrics, total = assess(net, dev, mac, device)
        quality = total / len(mac[0]) + metrics["macro"]
        if (
            quality > best
            and metrics["public"] >= baseline["public"] - 5
            and metrics["synthetic"] >= baseline["synthetic"] - 3
        ):
            selected = {
                k: v.detach().to("cpu", copy=True) for k, v in net.state_dict().items()
            }
            print("Selected epoch", epoch + 1)
            best = quality
    if selected is None:
        raise RuntimeError("No Mac checkpoint passed validation. Do not export.")
    torch.save(selected, CACHE / "mac-google.pt")


if __name__ == "__main__":
    train()
