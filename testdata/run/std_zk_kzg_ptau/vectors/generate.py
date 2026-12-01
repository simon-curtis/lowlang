import struct
import sys

from py_ecc import optimized_bls12_381 as bls
from py_ecc import optimized_bn128 as bn

CURVES = {
    "bn254": (bn, 32, bn.field_modulus, bn.curve_order, "bn128.ptau"),
    "bls12381": (bls, 48, bls.field_modulus, bls.curve_order, "bls12381.ptau"),
}

POLYNOMIALS = [
    [5, 4, 3, 2, 1],
    [7],
    [0, 1],
    [0x1234567890ABCDEF1234567890ABCDEF, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9],
]
POINTS = [0, 1, 2, 0xDEADBEEF, None]


def sections(data):
    assert data[:4] == b"ptau"
    count = struct.unpack_from("<I", data, 8)[0]
    at = 12
    out = {}
    for _ in range(count):
        kind, size = struct.unpack_from("<IQ", data, at)
        out[kind] = (at + 12, at + 12 + size)
        at += 12 + size
    return out


def element(data, at, n8, q):
    raw = int.from_bytes(data[at:at + n8], "little")
    return raw * pow(2 ** (8 * n8), -1, q) % q


def g1_points(m, data, n8, q):
    start, end = sections(data)[2]
    out = []
    for at in range(start, end, 2 * n8):
        x = element(data, at, n8, q)
        y = element(data, at + n8, n8, q)
        out.append((m.FQ(x), m.FQ(y), m.FQ(1)))
    return out


def tau_g2(m, data, n8, q):
    start, _ = sections(data)[3]
    at = start + 4 * n8
    c = [element(data, at + k * n8, n8, q) for k in range(4)]
    return (m.FQ2([c[0], c[1]]), m.FQ2([c[2], c[3]]), m.FQ2([1, 0]))


def g1_hex(m, p, n8):
    if m.is_inf(p):
        return ("40" if n8 == 48 else "00") + "00" * (2 * n8 - 1)
    x, y = m.normalize(p)
    return (int(x).to_bytes(n8, "big") + int(y).to_bytes(n8, "big")).hex()


def g2_hex(m, p, n8):
    x, y = m.normalize(p)
    parts = [x.coeffs[1], x.coeffs[0], y.coeffs[1], y.coeffs[0]]
    return b"".join(int(v).to_bytes(n8, "big") for v in parts).hex()


def msm(m, points, scalars):
    acc = m.Z1
    for p, s in zip(points, scalars):
        acc = m.add(acc, m.multiply(p, s))
    return acc


def divide(a, z, r):
    carry = 0
    quotient = [0] * max(len(a) - 1, 0)
    for i in range(len(a) - 1, -1, -1):
        if i < len(a) - 1:
            quotient[i] = carry
        carry = (carry * z + a[i]) % r
    return quotient, carry


def main(directory):
    for name, (m, n8, q, r, file) in CURVES.items():
        data = open(f"{directory}/{file}", "rb").read()
        powers = g1_points(m, data, n8, q)
        t2 = tau_g2(m, data, n8, q)
        assert m.pairing(m.G2, powers[1]) == m.pairing(t2, powers[0])
        print(f"{name} srs {len(powers)} {g1_hex(m, powers[1], n8)} {g1_hex(m, powers[-1], n8)}")
        print(f"{name} tau2 {g2_hex(m, t2, n8)}")
        for a in POLYNOMIALS:
            commitment = msm(m, powers, a)
            for z in POINTS:
                z = (r - 5) if z is None else z
                quotient, y = divide(a, z, r)
                proof = msm(m, powers, quotient)
                coefficients = ",".join(f"{v:x}" for v in a)
                print(f"{name} open {coefficients} {z:x} {y:064x} {g1_hex(m, commitment, n8)} {g1_hex(m, proof, n8)}")
                print(f"{name} wrong {g1_hex(m, commitment, n8)} {z:x} {(y + 1) % r:064x} {g1_hex(m, proof, n8)}")


main(sys.argv[1])
