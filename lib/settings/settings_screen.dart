import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import 'secrets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _keyController = TextEditingController();
  bool _obscured = true;
  bool _loading = true;
  bool _saving = false;
  String _voice = kDefaultVoice;

  Secrets get _secrets => context.read<Secrets>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = await _secrets.apiKey();
    final voice = await _secrets.voice();
    if (!mounted) return;
    setState(() {
      _keyController.text = key ?? '';
      _voice = voice ?? kDefaultVoice;
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await _secrets.setApiKey(_keyController.text.trim());
    await _secrets.setVoice(_voice);
    await _secrets.setModel(kGeminiLiveModel);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Saved')));
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Gemini API key',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Your own key. Stored encrypted on-device, never bundled or sent anywhere but Google.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _keyController,
                  obscureText: _obscured,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    hintText: 'AIza…',
                    suffixIcon: IconButton(
                      icon: Icon(
                          _obscured ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscured = !_obscured),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text('Voice',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _voice,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final v in kGeminiVoices)
                      DropdownMenuItem(value: v, child: Text(v)),
                  ],
                  onChanged: (v) => setState(() => _voice = v ?? kDefaultVoice),
                ),
                const SizedBox(height: 24),
                Text('Model',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(kGeminiLiveModel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    )),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Save'),
                ),
              ],
            ),
    );
  }
}
