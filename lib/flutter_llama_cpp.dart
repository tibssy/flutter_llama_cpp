import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/foundation.dart'; // Required for compute
import 'package:ffi/ffi.dart';

// --- C Type Definitions ---
typedef LoadModelC = Int32 Function(Pointer<Utf8> path);
typedef LoadModelDart = int Function(Pointer<Utf8> path);

typedef TokenCallbackC = Void Function(Pointer<Utf8> text);

typedef GenerateTextC =
    Void Function(
      Pointer<Utf8> prompt,
      Pointer<Utf8> stop,
      Pointer<NativeFunction<TokenCallbackC>> callback,
    );
typedef GenerateTextDart =
    void Function(
      Pointer<Utf8> prompt,
      Pointer<Utf8> stop,
      Pointer<NativeFunction<TokenCallbackC>> callback,
    );

// --- BACKGROUND TASK (Top Level) ---
// This runs in a separate thread.
// It receives ONLY primitive data (Strings and Ints).
void _generateTask(Map<String, dynamic> args) {
  final String prompt = args['prompt'];
  final String stopWord = args['stopWord'];
  final int callbackAddr = args['address'];

  // 1. Load Library
  final lib = Platform.isAndroid
      ? DynamicLibrary.open('libnative_llama.so')
      : DynamicLibrary.process();

  final generateFunc = lib.lookupFunction<GenerateTextC, GenerateTextDart>(
    'generate_text',
  );

  // 2. Convert to C Pointers
  final cPrompt = prompt.toNativeUtf8();
  final cStop = stopWord.toNativeUtf8();

  // 3. Reconstruct Callback from Integer Address
  final cCallback = Pointer<NativeFunction<TokenCallbackC>>.fromAddress(
    callbackAddr,
  );

  try {
    // 4. Block and Run C++ Loop
    generateFunc(cPrompt, cStop, cCallback);
  } finally {
    malloc.free(cPrompt);
    malloc.free(cStop);
  }
}

class FlutterLlamaCpp {
  late DynamicLibrary _lib;
  late LoadModelDart _loadModel;

  FlutterLlamaCpp() {
    if (Platform.isAndroid) {
      _lib = DynamicLibrary.open('libnative_llama.so');
    } else if (Platform.isIOS) {
      _lib = DynamicLibrary.process();
    } else {
      throw UnsupportedError("Only Android/iOS supported for now");
    }
    _loadModel = _lib.lookupFunction<LoadModelC, LoadModelDart>('load_model');
  }

  Future<bool> loadModel(String modelPath) async {
    final cPath = modelPath.toNativeUtf8();
    final result = _loadModel(cPath);
    malloc.free(cPath);
    return result == 0;
  }

  Stream<String> generate(String prompt, String stopWord) {
    final controller = StreamController<String>();

    // 1. Create Listener on Main Thread
    final callback = NativeCallable<TokenCallbackC>.listener((
      Pointer<Utf8> text,
    ) {
      final token = text.toDartString();
      controller.add(token);
    });

    // 2. Get the memory address of the listener (Just an Integer)
    final int callbackAddr = callback.nativeFunction.address;

    // 3. Prepare Arguments (Primitives only!)
    final args = {
      'prompt': prompt,
      'stopWord': stopWord,
      'address': callbackAddr,
    };

    // 4. Spawn Background Thread using compute
    // compute ensures strict isolation of arguments.
    compute(_generateTask, args)
        .then((_) {
          // Finished
          controller.close();
          callback.close();
        })
        .catchError((e) {
          // Error
          controller.addError(e);
          callback.close();
        });

    return controller.stream;
  }
}
