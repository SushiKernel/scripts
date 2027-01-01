#!/usr/bin/env python3
"""Troca os modulos e o dtb de um vendor_boot v4, preservando o ramdisk de recovery.
Uso: repack_vendor_boot.py original.img[.gz] pasta_modulos dtb saida.img
"""
import gzip, os, struct, subprocess, sys


def entries(data):
    i = 0
    while i + 110 <= len(data):
        if data[i:i+6] != b'070701':
            i += 4
            continue
        size = int(data[i+54:i+62], 16)
        nlen = int(data[i+94:i+102], 16)
        name = data[i+110:i+110+nlen-1].decode()
        start = (i + 110 + nlen + 3) & ~3
        end = (start + size + 3) & ~3
        if name != 'TRAILER!!!':
            yield name, data[i:end]
        i = end


def pad(b, n):
    return b + b'\0' * (-len(b) % n)


def entry(ino, name, mode, body=b''):
    n = name.encode() + b'\0'
    f = [ino, mode, 0, 0, 1, 0, len(body), 0, 0, 0, 0, len(n), 0]
    head = b'070701' + b''.join(b'%08X' % v for v in f) + n
    return pad(head, 4) + pad(body, 4)


def lz4(data, *args):
    return subprocess.run(['lz4', *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def main(src, moddir, dtb_path, out):
    img = (gzip.open if src.endswith('.gz') else open)(src, 'rb').read()
    assert img[:8] == b'VNDRBOOT', 'nao e um vendor_boot'
    ver, page = struct.unpack_from('<II', img, 8)
    assert ver == 4, 'esperado header v4'
    rsize = struct.unpack_from('<I', img, 24)[0]
    hsize, dsize = struct.unpack_from('<II', img, 2096)
    tsize, count, esize, bsize = struct.unpack_from('<IIII', img, 2112)
    al = lambda x: (x + page - 1) // page * page
    r = al(hsize)
    d = r + al(rsize)
    t = d + al(dsize)
    b = t + al(tsize)

    frags = []
    for i in range(count):
        e = bytearray(img[t+i*esize:t+(i+1)*esize])
        size, off, kind = struct.unpack_from('<III', e)
        frags.append([e, img[r+off:r+off+size], kind])
    main_frag = [f for f in frags if f[2] == 1]
    assert len(main_frag) == 1, 'ramdisk principal nao identificado'
    assert any(f[2] == 2 for f in frags), 'imagem sem ramdisk de recovery'

    cpio = lz4(main_frag[0][1], '-d')
    new = b''.join(raw for name, raw in entries(cpio) if not name.startswith('lib/modules/'))
    for i, name in enumerate(sorted(os.listdir(moddir))):
        with open(os.path.join(moddir, name), 'rb') as f:
            new += entry(0x100000 + i, 'lib/modules/' + name, 0o100644, f.read())
    new = pad(new + entry(0, 'TRAILER!!!', 0), 256)
    main_frag[0][1] = lz4(new, '-l', '-9')

    ramdisk, table = b'', b''
    for e, data, _ in frags:
        struct.pack_into('<II', e, 0, len(data), len(ramdisk))
        ramdisk += data
        table += bytes(e)

    dtb = open(dtb_path, 'rb').read()
    head = bytearray(img[:r])
    struct.pack_into('<I', head, 24, len(ramdisk))
    struct.pack_into('<I', head, 2100, len(dtb))
    body = bytes(head) + pad(ramdisk, page) + pad(dtb, page) + pad(table, page) + pad(img[b:b+bsize], page)

    # reposiciona o rodape AVB, se houver (o hash deixa de bater: exige bootloader desbloqueado)
    footer = img[-64:]
    if footer[:4] == b'AVBf':
        magic, major, minor, _, voff, vsize = struct.unpack_from('>4sIIQQQ', footer)
        vbmeta = img[voff:voff+vsize]
        orig = len(body)
        body += pad(vbmeta, page)
        assert len(body) + 64 <= len(img), 'imagem maior que a particao'
        body += b'\0' * (len(img) - len(body) - 64)
        body += struct.pack('>4sIIQQQ', magic, major, minor, orig, orig, vsize) + footer[36:]
    assert len(body) <= len(img), 'imagem maior que a particao'
    open(out, 'wb').write(body)
    print('vendor_boot: ramdisk %d bytes, dtb %d bytes' % (len(ramdisk), len(dtb)))


if __name__ == '__main__':
    main(*sys.argv[1:])

