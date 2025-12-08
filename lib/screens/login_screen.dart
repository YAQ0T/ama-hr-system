import 'package:flutter/material.dart';

import '../state/app_state.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 18),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('Local Attendance Login', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                widget.appState.allowedNetworks.isEmpty
                    ? 'Enter username and password. Runs on local network only.'
                    : 'Login allowed only on company Wi-Fi: ${widget.appState.allowedNetworks.join(', ')}',
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [BoxShadow(blurRadius: 12, color: Colors.black12)],
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _usernameController,
                      decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: widget.appState.busy
                            ? null
                            : () async {
                                final ok = await widget.appState.login(
                                  _usernameController.text.trim(),
                                  _passwordController.text.trim(),
                                );
                                if (!context.mounted) return;
                                if (!ok) {
                                  final message = widget.appState.error ?? 'Login failed';
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                                }
                              },
                        child: widget.appState.busy ? const CircularProgressIndicator() : const Text('Login'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.appState.error != null) Padding(padding: const EdgeInsets.all(8), child: Text(widget.appState.error!)),
          ],
        ),
      ),
    );
  }
}
