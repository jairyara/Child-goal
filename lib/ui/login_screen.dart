import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import 'ui_util.dart';

/// Inicio de sesión por PIN. La verificación ocurre en el Worker.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _family = TextEditingController(text: 'bucuru');
  final _pin = TextEditingController();
  String _profile = 'child';
  bool _loading = false;

  @override
  void dispose() {
    _family.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pin.text.length < 4) {
      showSnack(context, 'Ingresa tu PIN', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      await Api.instance.login(
        familyId: _family.text.trim(),
        profileId: _profile,
        pin: _pin.text.trim(),
      );
      // AuthGate enruta al cambiar la sesión.
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.videogame_asset, size: 56),
                    const SizedBox(height: 8),
                    Text('Misiones', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 24),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'child', label: Text('Niño'), icon: Icon(Icons.child_care)),
                        ButtonSegment(value: 'parent', label: Text('Padre'), icon: Icon(Icons.shield)),
                      ],
                      selected: {_profile},
                      onSelectionChanged: (s) => setState(() => _profile = s.first),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _family,
                      decoration: const InputDecoration(
                        labelText: 'Familia',
                        prefixIcon: Icon(Icons.home),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _pin,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'PIN',
                        prefixIcon: Icon(Icons.lock),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _loading ? null : _submit,
                        child: _loading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Entrar'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
