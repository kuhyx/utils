/// JSON exactly as Python's `json` module reads and writes it.
///
/// The apps sign ledger rows over the text of `json.dumps`, so one other byte
/// makes a genuine row look forged. Dart's own codec differs in the form of
/// floats, in big whole numbers, in key order and in what it escapes.
library;

export 'src/read.dart' show pythonJsonDecode, pythonJsonDecodeBytes;
export 'src/sign.dart' show rowIsGenuine, rowSignature;
export 'src/write.dart' show pythonFloat, pythonJsonEncode;
