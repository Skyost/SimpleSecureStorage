import 'dart:convert' show utf8;
import 'dart:typed_data';

/// A minimal [GVariant](https://docs.gtk.org/glib/struct.Variant.html) serializer, supporting the types used by
/// the libsecret file keyring.
///
/// Values are serialized in normal form and little-endian byte order, following the
/// [GVariant specification](https://people.gnome.org/~desrt/gvariant-serialisation.pdf).
/// Values are represented as follows :
///
/// * `y`, `u` and `t` : [int].
/// * `s` : [String].
/// * `ay` : [Uint8List].
/// * Other arrays : [List].
/// * Structures and dictionary entries : [List] of their members.
sealed class GVariantType {
  /// Creates a new GVariant type instance.
  const GVariantType();

  /// The alignment of this type.
  int get alignment;

  /// The size of this type, if it is fixed.
  int? get fixedSize;

  /// Serializes the [value].
  Uint8List encode(Object value);

  /// Deserializes the [data].
  Object decode(Uint8List data);
}

/// The `y` type.
class GVariantByte extends GVariantType {
  /// Creates a new byte type instance.
  const GVariantByte();

  @override
  int get alignment => 1;

  @override
  int get fixedSize => 1;

  @override
  Uint8List encode(Object value) => Uint8List.fromList([value as int]);

  @override
  Object decode(Uint8List data) => data.isEmpty ? 0 : data[0];
}

/// The `u` type.
class GVariantUint32 extends GVariantType {
  /// Creates a new uint32 type instance.
  const GVariantUint32();

  @override
  int get alignment => 4;

  @override
  int get fixedSize => 4;

  @override
  Uint8List encode(Object value) => Uint8List(4)..buffer.asByteData().setUint32(0, value as int, Endian.little);

  @override
  Object decode(Uint8List data) => data.length < 4 ? 0 : ByteData.sublistView(data).getUint32(0, Endian.little);
}

/// The `t` type.
class GVariantUint64 extends GVariantType {
  /// Creates a new uint64 type instance.
  const GVariantUint64();

  @override
  int get alignment => 8;

  @override
  int get fixedSize => 8;

  @override
  Uint8List encode(Object value) => Uint8List(8)..buffer.asByteData().setUint64(0, value as int, Endian.little);

  @override
  Object decode(Uint8List data) => data.length < 8 ? 0 : ByteData.sublistView(data).getUint64(0, Endian.little);
}

/// The `s` type.
class GVariantString extends GVariantType {
  /// Creates a new string type instance.
  const GVariantString();

  @override
  int get alignment => 1;

  @override
  int? get fixedSize => null;

  @override
  Uint8List encode(Object value) => Uint8List.fromList([...utf8.encode(value as String), 0]);

  @override
  Object decode(Uint8List data) {
    if (data.isEmpty || data.last != 0) {
      throw const FormatException('Invalid GVariant string.');
    }
    return utf8.decode(Uint8List.sublistView(data, 0, data.length - 1));
  }
}

/// The `a*` types.
class GVariantArray extends GVariantType {
  /// The element type.
  final GVariantType element;

  /// Creates a new array type instance.
  const GVariantArray(this.element);

  @override
  int get alignment => element.alignment;

  @override
  int? get fixedSize => null;

  @override
  Uint8List encode(Object value) {
    if (element is GVariantByte) {
      return Uint8List.fromList(value as List<int>);
    }
    final List<Object> values = (value as List).cast<Object>();
    final BytesBuilder builder = BytesBuilder(copy: false);
    final int? elementSize = element.fixedSize;
    if (elementSize != null) {
      for (final Object child in values) {
        builder.add(element.encode(child));
      }
      return builder.takeBytes();
    }
    final List<int> ends = [];
    int length = 0;
    for (final Object child in values) {
      final int padding = _padding(length, element.alignment);
      builder.add(Uint8List(padding));
      final Uint8List encoded = element.encode(child);
      builder.add(encoded);
      length += padding + encoded.length;
      ends.add(length);
    }
    return _appendOffsets(builder.takeBytes(), ends);
  }

  @override
  Object decode(Uint8List data) {
    if (element is GVariantByte) {
      return Uint8List.fromList(data);
    }
    final List<Object> result = [];
    final int? elementSize = element.fixedSize;
    if (elementSize != null) {
      if (data.length % elementSize != 0) {
        throw const FormatException('Invalid GVariant fixed size array.');
      }
      for (int start = 0; start < data.length; start += elementSize) {
        result.add(element.decode(Uint8List.sublistView(data, start, start + elementSize)));
      }
      return result;
    }
    if (data.isEmpty) {
      return result;
    }
    final int offsetSize = _offsetSize(data.length);
    final int offsetsStart = _readOffset(data, data.length - offsetSize, offsetSize);
    if (offsetsStart > data.length || (data.length - offsetsStart) % offsetSize != 0) {
      throw const FormatException('Invalid GVariant array framing offsets.');
    }
    int start = 0;
    for (int position = offsetsStart; position < data.length; position += offsetSize) {
      start = _align(start, element.alignment);
      final int end = _readOffset(data, position, offsetSize);
      if (end < start || end > offsetsStart) {
        throw const FormatException('Invalid GVariant array element.');
      }
      result.add(element.decode(Uint8List.sublistView(data, start, end)));
      start = end;
    }
    return result;
  }
}

/// The `(*)` types.
///
/// Dictionary entries (`{**}`) are serialized like two-member structures.
class GVariantStruct extends GVariantType {
  /// The member types.
  final List<GVariantType> members;

  /// Creates a new structure type instance.
  const GVariantStruct(this.members);

  @override
  int get alignment => members.fold(1, (alignment, member) => member.alignment > alignment ? member.alignment : alignment);

  @override
  int? get fixedSize {
    int size = 0;
    for (final GVariantType member in members) {
      final int? memberSize = member.fixedSize;
      if (memberSize == null) {
        return null;
      }
      size = _align(size, member.alignment) + memberSize;
    }
    return size == 0 ? 1 : _align(size, alignment);
  }

  @override
  Uint8List encode(Object value) {
    final List<Object> values = (value as List).cast<Object>();
    if (values.length != members.length) {
      throw ArgumentError.value(value, 'value', 'Expected ${members.length} members.');
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    final List<int> ends = [];
    int length = 0;
    for (int i = 0; i < members.length; i++) {
      final GVariantType member = members[i];
      final int padding = _padding(length, member.alignment);
      builder.add(Uint8List(padding));
      final Uint8List encoded = member.encode(values[i]);
      builder.add(encoded);
      length += padding + encoded.length;
      if (member.fixedSize == null && i < members.length - 1) {
        ends.add(length);
      }
    }
    final int? size = fixedSize;
    if (size != null) {
      builder.add(Uint8List(size - length));
      return builder.takeBytes();
    }
    // Framing offsets of structures are stored in reverse order.
    return _appendOffsets(builder.takeBytes(), ends.reversed.toList());
  }

  @override
  Object decode(Uint8List data) {
    final int offsetSize = _offsetSize(data.length);
    final int offsetCount = [for (int i = 0; i < members.length - 1; i++) members[i]].where((member) => member.fixedSize == null).length;
    final int bodyEnd = data.length - offsetCount * offsetSize;
    if (bodyEnd < 0) {
      throw const FormatException('Invalid GVariant structure framing offsets.');
    }
    final List<Object> result = [];
    int start = 0;
    int offsetIndex = 0;
    for (int i = 0; i < members.length; i++) {
      final GVariantType member = members[i];
      start = _align(start, member.alignment);
      final int? memberSize = member.fixedSize;
      final int end;
      if (memberSize != null) {
        end = start + memberSize;
      } else if (i == members.length - 1) {
        end = bodyEnd;
      } else {
        offsetIndex++;
        end = _readOffset(data, data.length - offsetIndex * offsetSize, offsetSize);
      }
      if (end < start || end > bodyEnd) {
        throw const FormatException('Invalid GVariant structure member.');
      }
      result.add(member.decode(Uint8List.sublistView(data, start, end)));
      start = end;
    }
    return result;
  }
}

/// Returns the [value] rounded up to the given [alignment].
int _align(int value, int alignment) => (value + alignment - 1) & ~(alignment - 1);

/// Returns the padding to add after [length] bytes to respect the [alignment].
int _padding(int length, int alignment) => _align(length, alignment) - length;

/// Returns the size of the framing offsets of a container of the given [size].
int _offsetSize(int size) => switch (size) {
  0 => 0,
  <= 0xff => 1,
  <= 0xffff => 2,
  <= 0xffffffff => 4,
  _ => 8,
};

/// Reads a framing offset.
int _readOffset(Uint8List data, int position, int size) {
  int result = 0;
  for (int i = size - 1; i >= 0; i--) {
    result = (result << 8) | data[position + i];
  }
  return result;
}

/// Appends the given framing [offsets] to the [body].
Uint8List _appendOffsets(Uint8List body, List<int> offsets) {
  if (offsets.isEmpty) {
    return body;
  }
  int offsetSize = 8;
  for (final int size in [1, 2, 4]) {
    if (body.length + size * offsets.length <= (1 << (size * 8)) - 1) {
      offsetSize = size;
      break;
    }
  }
  final Uint8List result = Uint8List(body.length + offsetSize * offsets.length)..setAll(0, body);
  int position = body.length;
  for (final int offset in offsets) {
    for (int i = 0; i < offsetSize; i++) {
      result[position++] = (offset >> (i * 8)) & 0xff;
    }
  }
  return result;
}
