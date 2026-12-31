def sawtooth(acc):
    # indices of rejects; look for 3 rejects with gaps of exactly 2 (one accept between)
    rej = [i for i, a in enumerate(acc) if not a]
    for k in range(len(rej) - 2):
        if rej[k+1] - rej[k] == 2 and rej[k+2] - rej[k+1] == 2:
            return True
    return False
