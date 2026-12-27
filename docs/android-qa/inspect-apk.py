#!/usr/bin/env python3
"""Read standard APK metadata/native inventory without the Android toolchain.

This never verifies Android signature scheme integrity. The final gate is still
`apksigner verify`. Provided for read-only baseline/diagnostic comparison.
"""

import argparse
import collections
import json
import pathlib
import struct
import zipfile


def unpack(format_, data, offset):
    return struct.unpack_from('<' + format_, data, offset)


def parse_strings(data, chunk, header_size, size):
    count, _, flags, start, _ = unpack('IIIII', data, chunk + 8)
    if count > (size - header_size) // 4:
        raise ValueError('bad string pool count')
    utf8 = flags & 0x100
    strings = []
    for i in range(count):
        relative, = unpack('I', data, chunk + header_size + i * 4)
        position = chunk + start + relative
        if not chunk <= position < chunk + size:
            raise ValueError('bad string pool offset')
        if utf8:
            # Skip the UTF-16 code-unit count, then read the byte count.
            position += 2 if data[position] & 0x80 else 1
            lead = data[position]
            position += 1
            if lead & 0x80:
                lead = ((lead & 0x7f) << 8) | data[position]
                position += 1
            length = lead
            codec = 'utf-8'
        else:
            lead, = unpack('H', data, position)
            position += 2
            if lead & 0x8000:
                tail, = unpack('H', data, position)
                lead = ((lead & 0x7fff) << 16) | tail
                position += 2
            length = lead * 2
            codec = 'utf-16le'
        if position + length > chunk + size:
            raise ValueError('bad string pool length')
        strings.append(data[position:position + length].decode(codec))
    return strings


def parse_manifest(data):
    xml_type, xml_header, xml_size = unpack('HHI', data, 0)
    if xml_type != 3 or not 8 <= xml_header <= xml_size == len(data):
        raise ValueError('not an Android binary manifest')
    chunk = xml_header
    strings = None
    nodes = collections.defaultdict(list)
    while chunk < xml_size:
        kind, header_size, size = unpack('HHI', data, chunk)
        if not 8 <= header_size <= size <= xml_size - chunk:
            raise ValueError('bad XML chunk')
        if kind == 0x0001:
            strings = parse_strings(data, chunk, header_size, size)
        elif kind == 0x0102:
            if strings is None or header_size < 16:
                raise ValueError('bad binary XML element')
            base = chunk + header_size
            _, name, attr_offset, attr_size, attr_count = unpack('IIHHH', data, base)
            if attr_size < 20 or base + attr_offset + attr_size * attr_count > chunk + size:
                raise ValueError('bad binary XML attribute list')
            attrs = {}
            for i in range(attr_count):
                pos = base + attr_offset + i * attr_size
                _, key, raw, _, _, datatype, value = unpack('IIIHBBI', data, pos)
                if datatype == 3:
                    decoded = strings[value]
                elif datatype == 0x12:
                    decoded = bool(value)
                elif datatype == 0x01:
                    decoded = f'@0x{value:08x}'
                elif raw != 0xffffffff:
                    decoded = strings[raw]
                else:
                    decoded = value
                attrs[strings[key]] = decoded
            nodes[strings[name]].append(attrs)
        chunk += size
    if len(nodes['manifest']) != 1:
        raise ValueError('APK must have exactly one manifest')
    return nodes


ELF_MACHINE = {
    'armeabi-v7a': (1, 40),
    'arm64-v8a': (2, 183),
    'x86_64': (2, 62),
}


def verify_elf(header, abi, name):
    if len(header) < 20 or header[:4] != b'\x7fELF' or header[5] != 1:
        raise ValueError(f'not a little-endian ELF native library: {name}')
    condition = ELF_MACHINE.get(abi)
    observed = (header[4], unpack('H', header, 18)[0])
    if condition is None or observed != condition:
        raise ValueError(f'ELF architecture mismatch in {name}: {observed}')


def declared_permissions(nodes):
    # All recognized Android permission declaration forms, including SDK gates.
    return sorted({item['name'] for tag in
                   ('uses-permission', 'uses-permission-sdk-23', 'uses-permission-sdk-m')
                   for item in nodes.get(tag, ()) if 'name' in item})


def assert_offline(result):
    if 'android.permission.INTERNET' in result['declaredPermissions']:
        raise ValueError('Release APK declares android.permission.INTERNET; expected offline build')


def inspect_apk(path):
    with zipfile.ZipFile(path) as apk:
        nodes = parse_manifest(apk.read('AndroidManifest.xml'))
        inventory = collections.defaultdict(list)
        for name in apk.namelist():
            parts = name.split('/')
            if len(parts) == 3 and parts[0] == 'lib' and parts[2].endswith('.so'):
                with apk.open(name) as native:
                    verify_elf(native.read(20), parts[1], name)
                inventory[parts[1]].append(parts[2])
    manifest = nodes['manifest'][0]
    android_sdk = nodes['uses-sdk'][0] if nodes['uses-sdk'] else {}
    app = nodes['application'][0] if nodes['application'] else {}
    aliases = nodes.get('activity-alias', ())
    return {
        'applicationId': manifest['package'],
        'label': app.get('label'),
        'aliasLabels': sorted({item.get('label') for item in aliases
                               if item.get('label') is not None}),
        'versionName': manifest.get('versionName'),
        'versionCode': manifest.get('versionCode'),
        'minSdkVersion': android_sdk.get('minSdkVersion'),
        'targetSdkVersion': android_sdk.get('targetSdkVersion'),
        'debuggable': app.get('debuggable', False),
        'launcherAliases': [item.get('name') for item in aliases],
        'components': {tag: [item.get('name') for item in nodes.get(tag, ())]
                       for tag in ('activity', 'service', 'receiver')},
        'declaredPermissions': declared_permissions(nodes),
        'nativeLibraries': dict(sorted((abi, sorted(libs)) for abi, libs in inventory.items())),
        'fileBytes': path.stat().st_size,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('APK', type=pathlib.Path)
    parser.add_argument('--expect-id')
    parser.add_argument('--expect-name')
    parser.add_argument('--expect-code', type=int)
    parser.add_argument('--expect-abis', help='comma-separated')
    parser.add_argument('--require-aot', action='store_true')
    parser.add_argument('--require-offline', action='store_true',
                        help='reject INTERNET in the installed APK manifest')
    args = parser.parse_args()
    result = inspect_apk(args.APK)
    print(json.dumps(result, indent=2, sort_keys=True))
    for key, wanted in [('applicationId', args.expect_id), ('versionName', args.expect_name), ('versionCode', args.expect_code)]:
        if wanted is not None and result[key] != wanted:
            raise SystemExit(f'Expected {key} {wanted!r}, found {result[key]!r}')
    if args.require_offline:
        try:
            assert_offline(result)
        except ValueError as error:
            raise SystemExit(str(error))
    abis = result['nativeLibraries']
    if args.expect_abis and set(args.expect_abis.split(',')) != set(abis):
        raise SystemExit(f'Expected ABIs {args.expect_abis}, found {", ".join(abis)}')
    if args.require_aot:
        if result['debuggable']:
            raise SystemExit('Release check found android:debuggable=true')
        for abi, libs in abis.items():
            missing = {'libapp.so', 'libflutter.so', 'libsqlite3.so'}.difference(libs)
            if missing:
                raise SystemExit(f'Missing expected AOT/SQLite libraries for {abi}: {", ".join(sorted(missing))}')


if __name__ == '__main__':
    main()
