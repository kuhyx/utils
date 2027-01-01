/// The parts of Python that a port must match byte for byte.
///
/// JSON text and ledger signatures (one other byte makes a genuine row look
/// forged), the calendar `Day`, how Python reads a float or an ISO time, and
/// how it splits text and paths.
library;

export 'src/day.dart' show Day, dayOfSeconds, secondsOf;
export 'src/fnmatch.dart' show fnmatch, globPattern;
export 'src/number.dart' show pythonFixed, pythonGeneral;
export 'src/path.dart' show PythonPath;
export 'src/pattern.dart' show pythonRegExp;
export 'src/read.dart' show pythonJsonDecode, pythonJsonDecodeBytes;
export 'src/scalar.dart'
    show
        pythonFloatOf,
        pythonInstantOf,
        pythonReprOf,
        pythonStrOf,
        pythonStrip,
        pythonTruthOf;
export 'src/sign.dart' show rowIsGenuine, rowSignature;
export 'src/text.dart'
    show
        compareByCodePoint,
        pythonReadText,
        pythonSpaceClass,
        pythonSplitLines,
        pythonWordClass;
export 'src/write.dart' show pythonFloat, pythonJsonEncode;
