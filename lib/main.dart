import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CodeModifierApp());
}

class CodeModifierApp extends StatelessWidget {
  const CodeModifierApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Code Modifier (Ollama)',
      theme: ThemeData(useMaterial3: true),
      home: const HomePage(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _requirementsController = TextEditingController();

  String? _pickedPath;
  String _originalCode = '';
  String _modifiedCode = '';
  bool _busy = false;

  final String _model = "qwen2.5-coder:7b";

  final String _ollamaBaseUrl = "http://localhost:11434";

  @override
  void dispose() {
    _requirementsController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'py',
          'js',
          'ts',
          'java',
          'dart',
          'kt',
          'swift',
          'txt',
          'md'
        ],
      );
      if (result == null || result.files.single.path == null) return;

      final path = result.files.single.path!;
      final code = await File(path).readAsString(encoding: utf8);

      setState(() {
        _pickedPath = path;
        _originalCode = code;
        _modifiedCode = '';
      });
    } catch (e) {
      _showError("Failed to pick/read file: $e");
    }
  }

  Future<void> _saveModifiedAs() async {
    if (_modifiedCode.trim().isEmpty) {
      _showError("Nothing to save yet (no modified code).");
      return;
    }

    try {
      final baseName =
      _pickedPath == null ? "modified.txt" : "modified_${p.basename(_pickedPath!)}";
      final outputPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save modified file as',
        fileName: baseName,
      );

      if (outputPath == null) return;

      await File(outputPath).writeAsString(_modifiedCode, encoding: utf8);
      _showInfo("Saved to:\n$outputPath");
    } catch (e) {
      _showError("Failed to save file: $e");
    }
  }

  Future<void> _generateModifiedCode() async {
    final requirements = _requirementsController.text.trim();

    if (_originalCode.trim().isEmpty) {
      _showError("Please pick a file first.");
      return;
    }
    if (requirements.isEmpty) {
      _showError("Please type your modification requirements.");
      return;
    }

    setState(() {
      _busy = true;
    });

    try {
      final prompt = _buildPrompt(
        code: _originalCode,
        requirements: requirements,
      );

      final outputText = await _callOllamaGenerate(
        model: _model,
        prompt: prompt,
      );

      setState(() {
        _modifiedCode = outputText;
      });

      if (_modifiedCode.trim().isEmpty) {
        _showError("Model returned empty output. Try more specific requirements.");
      }
    } catch (e) {
      _showError("Generation failed: $e");
    } finally {
      setState(() {
        _busy = false;
      });
    }
  }

  String _buildPrompt({required String code, required String requirements}) {
    return """
You are a strict code transformation engine.

GOAL:
$requirements

STRICT RULES (MUST FOLLOW ALL):
- Return the FULL file contents
- DO NOT add ``` or ```dart
- DO NOT add explanations
- DO NOT add comments unless already present
- DO NOT use ellipsis (...)
- DO NOT output placeholders
- Output MUST start with valid code, not text
- Output MUST end with valid code, not text
- Do NOT reformat unrelated code.
- Modify the minimum number of lines

INPUT FILE:
$code
""";
  }

  Future<String> _callOllamaGenerate({
    required String model,
    required String prompt,
  }) async {
    final uri = Uri.parse("$_ollamaBaseUrl/api/generate");

    final body = {
      "model": model,
      "prompt": prompt,
      "stream": false,
      "options": {
        "temperature": 0.2,
      }
    };

    http.Response resp;
    try {
      resp = await http.post(
        uri,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(body),
      );
    } on SocketException catch (e) {
      throw Exception(
          "Could not reach Ollama at $_ollamaBaseUrl. Is Ollama running? (ollama serve)\n$e");
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception("Ollama error (HTTP ${resp.statusCode}): ${resp.body}");
    }

    final data = jsonDecode(resp.body);
    final out = data["response"]?.toString() ?? "";
    return out;
  }

  void _showError(String msg) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Error"),
        content: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("OK")),
        ],
      ),
    );
  }

  void _showInfo(String msg) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Info"),
        content: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("OK")),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pickedName = _pickedPath == null ? "(none)" : p.basename(_pickedPath!);

    return Scaffold(
      appBar: AppBar(
        title: const Text("Code Modifier"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _busy ? null : _pickFile,
                  icon: const Icon(Icons.upload_file),
                  label: const Text("Pick File"),
                ),
                const SizedBox(width: 12),
                Text("Model: $_model"),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Text("Selected: $pickedName"),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _requirementsController,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: "Requirements / Instructions",
                hintText:
                "Example: Fix errors, refactor into functions, add CLI args, preserve behavior, output full code only...",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _busy ? null : _generateModifiedCode,
                  icon: _busy
                      ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                      : const Icon(Icons.auto_fix_high),
                  label: Text(_busy ? "Generating..." : "Modify with Ollama"),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _saveModifiedAs,
                  icon: const Icon(Icons.save),
                  label: const Text("Save Modified As..."),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _CodePane(
                      title: "Original",
                      text: _originalCode,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _CodePane(
                      title: "Modified (Ollama output)",
                      text: _modifiedCode,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodePane extends StatelessWidget {
  final String title;
  final String text;

  const _CodePane({
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: SelectableText(
                text.isEmpty ? "(empty)" : text,
                style: const TextStyle(fontFamily: "monospace", fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
