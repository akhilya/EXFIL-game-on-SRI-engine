# Минимальный парсер minidump: стек падающего треда + возвраты в Engine.dll
import struct, sys

data = open('engine_build/bin/crash.dmp', 'rb').read()
sig, ver, nstreams, dirrva = struct.unpack_from('<IIII', data, 0)
assert sig == 0x504d444d, hex(sig)

streams = {}
for i in range(nstreams):
    stype, size, rva = struct.unpack_from('<III', data, dirrva + i*12)
    streams[stype] = (rva, size)

# thread list = 3, memory list = 5? memory64list=9, modulelist=4, exception=6, memoryinfolist? нам нужны: threads(3), modules(4), exception(6), memory64(9) или memorylist(5)
# parse modules for Engine.dll base
modbase = {}
if 4 in streams:
    rva, size = streams[4]
    count = struct.unpack_from('<I', data, rva)[0]
    off = rva + 4
    for i in range(count):
        base, size_, chk, ts, _, _, _, _, _, _, _, _, _, name_rva = struct.unpack_from('<QIIIIIHHIIIIII', data, off)[:14]
        # проще: base в первых 8 байтах, имя — minidump string по name_rva (смещение 0x40 в записи? размер записи 108)
        rec = off
        base = struct.unpack_from('<Q', data, rec)[0]
        name_rva = struct.unpack_from('<I', data, rec + 0x40)[0]
        slen = struct.unpack_from('<I', data, name_rva)[0]
        name = data[name_rva+4:name_rva+4+slen].decode('utf-16-le', 'replace')
        modbase[name.split(chr(92))[-1].lower()] = (base, struct.unpack_from("<I", data, rec+8)[0])
        off += 108

# exception stream: thread id + context
if 6 in streams:
    rva, size = streams[6]
    tid = struct.unpack_from('<I', data, rva)[0]
    print('crashing thread:', tid)

# собрать всю память из memory64 (9) или memorylist(5)
mems = []
if 9 in streams:
    rva, size = streams[9]
    count, baseoff = struct.unpack_from('<IQ', data, rva)
    off = rva + 16
    for i in range(count):
        start, length = struct.unpack_from('<QQ', data, off)
        mems.append((start, data[baseoff:baseoff+length]))
        baseoff += length
        off += 16
elif 5 in streams:
    rva, size = streams[5]
    count = struct.unpack_from('<I', data, rva)[0]
    off = rva + 4
    for i in range(count):
        start, size_, rva2 = struct.unpack_from('<QII', data, off)
        mems.append((start, data[rva2:rva2+size_]))
        off += 16

eng = modbase.get('engine.dll')
if not eng:
    print('Engine.dll not in modules!', list(modbase.keys())[:8])
    sys.exit(1)
print(f'Engine.dll base={eng[0]:x} size={eng[1]:x}')

# скан памяти на qwords в диапазоне Engine.dll
hits = []
for start, buf in mems:
    for i in range(0, len(buf)-8, 8):
        val = struct.unpack_from('<Q', buf, i)[0]
        if eng[0] < val < eng[0] + eng[1]:
            hits.append((start+i, val - eng[0]))
# dedupe сохранить порядок стека
seen = set()
out = []
for addr, off in hits:
    if off not in seen:
        seen.add(off)
        out.append((addr, off))
print(f'{len(out)} return-address candidates into Engine.dll:')
for addr, off in out[:14]:
    print(f'  stack@{addr:x} -> Engine.dll+0x{off:x}')
