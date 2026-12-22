"""Independent synthetic RR generator + artifact injectors (stdlib only).

Stream representation (what the app would see): list of items
    ("b", rr_ms, tag, event_id)   tag: 'N' normal (should be accepted)
                                       'A' artifact (should be rejected)
                                       'M' ambiguous (deviation inside normal
                                         physiological range; either is ok)
    ("g",)                        addGap() call before the next beat
"""
import math

TICK = 1000.0 / 1024.0  # ANT/BLE RR resolution (1/1024 s)


def quant(x):
    return round(x / TICK) * TICK


# ------------------------------------------------------------- clean RR -----
def _warp(phase, p_in):
    """Asymmetric respiratory waveform in [-1, 1]. +1 = longest RR (end of
    exhalation), -1 = shortest RR (end of inhalation). Inhalation (RR
    shortening) occupies fraction p_in < 0.5 of the cycle => faster than
    exhalation."""
    phase -= math.floor(phase)
    if phase < p_in:
        th = math.pi * phase / p_in
    else:
        th = math.pi + math.pi * (phase - p_in) / (1.0 - p_in)
    return math.cos(th)


def orth_profile(tau, T_fall, A, A_ss, T_rec, shape="ease"):
    """Fractional change of mean RR at time tau after stand onset (<=0).
    Fast initial fall (ease-out) to -A at T_fall, then partial recovery to
    -A_ss with time constant T_rec/3, ie. the classical HR overshoot."""
    if tau <= 0:
        return 0.0
    if shape == "delayed":                  # ~3 s lag, then the ease-out fall
        tau = tau - 3.0
        if tau <= 0:
            return 0.0
    if shape == "overshoot":                # deeper peak, then settle
        A = 1.35 * A
    if tau < T_fall:
        x = tau / T_fall
        if shape == "linear":
            return -A * x
        if shape == "smooth":               # sigmoid
            return -A * (3 * x * x - 2 * x ** 3)
        if shape == "twostage":             # fast 55%, plateau, then rest
            if x < 0.25:
                return -0.55 * A * (x / 0.25)
            if x < 0.5:
                return -0.55 * A
            y = (x - 0.5) / 0.5
            return -(0.55 + 0.45 * (3 * y * y - 2 * y ** 3)) * A
        return -A * (1.0 - (1.0 - x) ** 2)
    return -(A_ss + (A - A_ss) * math.exp(-(tau - T_fall) / (T_rec / 3.0)))


def gen_clean(rng, dur_s=180.0, mean_rr=1000.0, br=12.0, rsa_amp=0.10,
              p_in=0.4, noise_sd=8.0, drift_amp=0.03, target_rmssd=None,
              ortho=None, sighs=0):
    """Return (rr_list, info). rsa_amp = peak deviation as a fraction of mean
    RR (so 0.30 => RR swings +-30%).

    ortho = dict(onset, T_fall, A, A_ss, T_rec, rsa_scale)
    """
    ph = rng.random()
    lf_ph = [rng.random() * 2 * math.pi for _ in range(3)]
    lf_f = [rng.uniform(0.008, 0.02), rng.uniform(0.02, 0.04),
            rng.uniform(0.04, 0.05)]
    lf_a = [drift_amp * w for w in (1.0, 0.6, 0.3)]
    fm_ph, am_ph = rng.random() * 6.28, rng.random() * 6.28
    t = 0.0
    out, lows, info_t = [], [], []
    n = 0
    while t < dur_s:
        # slowly varying breathing frequency / depth
        fb = br / 60.0 * (1.0 + 0.04 * math.sin(2 * math.pi * t / 41.0 + fm_ph))
        amp_mod = 1.0 + 0.15 * math.sin(2 * math.pi * t / 57.0 + am_ph)
        drift = sum(a * math.sin(2 * math.pi * fq * t + p)
                    for a, fq, p in zip(lf_a, lf_f, lf_ph, strict=False))
        scale = 1.0
        rsa_scale = 1.0
        if ortho is not None:
            scale = 1.0 + orth_profile(t - ortho["onset"], ortho["T_fall"],
                                       ortho["A"], ortho["A_ss"],
                                       ortho["T_rec"],
                                       ortho.get("shape", "ease"))
            if t >= ortho["onset"]:
                rsa_scale = ortho["rsa_scale"]
        low = mean_rr * scale * (1.0 + drift)
        resp = rsa_amp * rsa_scale * amp_mod * _warp(ph, p_in) * low
        noise = rng.gauss(0.0, noise_sd) * (scale if scale < 1 else 1.0)
        rr = low + resp + noise
        out.append(rr)
        lows.append(low)
        info_t.append(t)
        # advance phase by one beat
        ph += fb * rr / 1000.0
        t += rr / 1000.0
        n += 1
    if target_rmssd is not None:
        cur = rmssd(out)
        s = target_rmssd / cur if cur > 0 else 1.0
        out = [l + s * (r - l) for r, l in zip(out, lows, strict=False)]
    for _ in range(sighs):
        # legit deep-breath / sigh transient: fast shortening then rebound
        i = rng.randint(8, max(9, len(out) - 12))
        for k, m in enumerate((0.88, 0.82, 0.92, 1.12, 1.18, 1.08, 1.02)):
            if i + k < len(out):
                out[i + k] *= m
    out = [min(max(quant(x), 320.0), 1990.0) for x in out]
    return out, {"t": info_t, "lows": lows}


def rmssd(rr):
    if len(rr) < 2:
        return 0.0
    s = sum((b - a) ** 2 for a, b in zip(rr, rr[1:], strict=False))
    return math.sqrt(s / (len(rr) - 1))


def rmssd_pairs(rr, skip_pairs=()):
    skip = set(skip_pairs)
    s, n = 0.0, 0
    for j in range(len(rr) - 1):
        if j in skip:
            continue
        s += (rr[j + 1] - rr[j]) ** 2
        n += 1
    return math.sqrt(s / n) if n else 0.0


# --------------------------------------------------------------- bases ------
def base_series(rng, kind, dur_s=180.0):
    """Named base-series recipes; random draws inside each recipe."""
    mean = rng.uniform(700, 1500)
    p_in = rng.uniform(0.30, 0.45)
    drift = rng.uniform(0.01, 0.04)
    noise = rng.uniform(4, 15)
    if kind == "normal":
        return gen_clean(rng, dur_s, mean, rng.choice((9, 12, 15)),
                         rng.uniform(0.04, 0.12), p_in, noise, drift)
    if kind == "highrsa":
        b = rng.choice((6, 9))
        return gen_clean(rng, dur_s, mean, b,
                         rng.uniform(0.12, 0.20) if b == 6
                         else rng.uniform(0.10, 0.15), p_in, noise, drift)
    if kind == "lowhrv":
        return gen_clean(rng, dur_s, rng.uniform(700, 1100),
                         rng.choice((12, 15)), 0.015, p_in, 6.0, drift,
                         target_rmssd=rng.uniform(10, 25))
    if kind == "verylow":
        return gen_clean(rng, dur_s, rng.uniform(650, 950),
                         rng.choice((12, 15)), 0.008, p_in, 4.0,
                         rng.uniform(0.005, 0.02),
                         target_rmssd=rng.uniform(4, 9))
    raise ValueError(kind)


def base_mix(rng, dur_s=180.0):
    kind = rng.choice(("normal", "normal", "normal", "highrsa", "lowhrv",
                       "lowhrv", "verylow"))
    rr, info = base_series(rng, kind, dur_s)
    info["kind"] = kind
    return rr, info


# ------------------------------------------------------------ injectors -----
def _ref(c, i):
    lo = max(0, i - 2)
    seg = c[lo:i + 1]
    return sum(seg) / len(seg)


def _tag(dev):
    return "A" if dev > 0.15 else "M"


def inject(rng, clean, kind, pos, eid):
    """Return (items replacing clean[pos:pos+span], span) for one event of
    `kind` at index pos. Composite kinds "gap+pvc" etc: a sensor gap whose
    first post-gap beat is immediately an artifact."""
    c = clean
    if "+" in kind:
        items, off = [], 0
        for tok in kind.split("+"):
            if tok[0] == "n" and tok[1:].isdigit():      # K normal beats
                for j in range(int(tok[1:])):
                    items.append(("b", c[pos + off + j], "N", -1))
                off += int(tok[1:])
            else:
                ti, tspan = inject(rng, clean, tok, pos + off, eid)
                items += ti
                off += tspan
        return items, off
    ref = _ref(c, pos)
    if kind == "pvc_ho":                    # held-out: 15-30% premature, full pause
        k = rng.uniform(0.70, 0.85)
        a = k * ref
        b = c[pos] + c[pos + 1] - a
        return [("b", a, _tag(abs(a - ref) / ref), eid),
                ("b", b, _tag(abs(b - ref) / ref), eid)], 2
    if kind == "pac_ho":                    # held-out: 15-30% premature, partial pause
        k = rng.uniform(0.70, 0.85)
        p = rng.uniform(1.0, 1.25)
        a, b = k * ref, p * ref
        return [("b", a, _tag(abs(a - ref) / ref), eid),
                ("b", b, _tag(abs(b - ref) / ref), eid)], 2
    if kind == "outlier_ho":
        v = c[pos] * (1 + rng.choice((-1, 1)) * rng.uniform(0.15, 0.30))
        return [("b", v, _tag(abs(v - ref) / ref), eid)], 1
    ref = _ref(c, pos)
    if kind == "pvc":                       # full compensatory pause
        k = rng.uniform(0.50, 0.80)
        a = k * ref
        b = c[pos] + c[pos + 1] - a
        items = [("b", a, "A", eid), ("b", b, _tag(abs(b - ref) / ref), eid)]
        return items, 2
    if kind == "pac":                       # partial compensation
        k = rng.uniform(0.60, 0.82)
        p = rng.uniform(1.0, 1.28)
        a, b = k * ref, p * ref
        items = [("b", a, "A", eid), ("b", b, _tag(abs(b - ref) / ref), eid)]
        return items, 2
    if kind == "missed":                    # one beat not detected
        items = [("b", c[pos] + c[pos + 1], "A", eid)]
        return items, 2
    if kind == "extra":                     # spurious extra detection
        u = rng.uniform(0.3, 0.7)
        a, b = u * c[pos], (1 - u) * c[pos]
        items = [("b", a, _tag(abs(a - ref) / ref), eid),
                 ("b", b, _tag(abs(b - ref) / ref), eid)]
        return items, 1
    if kind == "outlier":
        s = rng.choice((-1, 1))
        v = c[pos] * (1 + s * rng.uniform(0.30, 0.80))
        return [("b", v, "A", eid)], 1
    if kind == "burst":
        m = rng.choice((2, 3, 4))
        items = []
        for k in range(m):
            if pos + k >= len(c):
                break
            s = rng.choice((-1, 1))
            v = c[pos + k] * (1 + s * rng.uniform(0.18, 0.55))
            items.append(("b", v, _tag(abs(v - ref) / ref), eid))
        return items, len(items)
    if kind == "burst4":                    # exactly 4 (reseed edge)
        items = []
        for k in range(4):
            s = rng.choice((-1, 1))
            v = c[pos + k] * (1 + s * rng.uniform(0.25, 0.55))
            items.append(("b", v, _tag(abs(v - ref) / ref), eid))
        return items, 4
    if kind == "burst6":
        items = []
        for k in range(6):
            s = rng.choice((-1, 1))
            v = c[pos + k] * (1 + s * rng.uniform(0.25, 0.55))
            items.append(("b", v, _tag(abs(v - ref) / ref), eid))
        return items, 6
    if kind == "bigeminy":                  # run of 4 PVC couplets
        items = []
        j = pos
        for _ in range(4):
            r2 = _ref(c, j)
            k = rng.uniform(0.55, 0.75)
            a = k * r2
            b = c[j] + c[j + 1] - a
            items.append(("b", a, "A", eid))
            items.append(("b", b, _tag(abs(b - r2) / r2), eid))
            j += 2
        return items, 8
    if kind == "gap":
        g = rng.randint(2, 8)
        # beats pos..pos+g-1 lost; sensor reconnects, first beat is clean
        return [("g", g, pos, 0)], g
    if kind == "gap_span":
        g = rng.randint(2, 8)
        lost = sum(c[pos:pos + g])
        v = c[pos + g] + lost            # first RR after gap spans the gap
        tag = "A"
        return [("g", g, pos, 1), ("b", v, tag, eid)], g + 1
    raise ValueError(kind)


SPAN = {"pvc": 2, "pac": 2, "missed": 2, "extra": 1, "outlier": 1,
        "burst": 4, "burst4": 4, "burst6": 6, "bigeminy": 8, "gap": 9,
        "gap_span": 10, "pvc_ho": 2, "pac_ho": 2, "outlier_ho": 1}


def span_of(kind):
    if "+" in kind:
        return sum(int(t[1:]) if (t[0] == "n" and t[1:].isdigit()) else SPAN[t]
                   for t in kind.split("+"))
    return SPAN[kind]


def contaminate(rng, clean, kinds, n_events, min_pos=4, spacing=9,
                fixed_pos=None):
    """Build a stream from `clean` by injecting n_events events whose kinds
    are drawn from `kinds`. Returns (stream, events, skip_pairs).
    events: list of dict(kind, first_stream_idx, n_items)
    skip_pairs: clean-series pair indices that straddle a gap (excluded from
    ground truth since no pair can be formed across a sensor dropout)."""
    n = len(clean)
    # choose positions
    picks = []
    tries = 0
    want = n_events if fixed_pos is None else len(fixed_pos)
    while len(picks) < want and tries < 2000:
        tries += 1
        kind = rng.choice(kinds)
        if fixed_pos is not None:
            pos = fixed_pos[len(picks)]
        else:
            hi = n - span_of(kind) - 3
            if hi < min_pos:
                continue
            pos = rng.randint(min_pos, hi)
        if pos + span_of(kind) + 2 >= n:
            continue
        if fixed_pos is None and any(
                abs(pos - p) < spacing + span_of(k) for p, k, _ in picks):
            continue
        picks.append((pos, kind, len(picks)))
    picks.sort()
    stream, events, skip = [], [], []
    i = 0
    pi = 0
    while i < n:
        if pi < len(picks) and picks[pi][0] == i:
            pos, kind, eid = picks[pi]
            items, span = inject(rng, clean, kind, pos, eid)
            events.append({"kind": kind, "first": len(stream),
                           "n": len(items), "pos": pos})
            stream.extend(items)
            for it in items:
                if it[0] == "g":      # it[1]=beats lost, it[2]=clean idx, it[3]=extra
                    skip.extend(range(it[2] - 1, it[2] + it[1] + it[3]))
            i += span
            pi += 1
        else:
            stream.append(("b", clean[i], "N", -1))
            i += 1
    return stream, events, skip


def clean_stream(clean):
    return [("b", x, "N", -1) for x in clean]
