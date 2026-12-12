import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/notice.dart';
import '../core/theme.dart';

/// دخول / تسجيل عضو جديد (بريد + كلمة مرور، بلا SMS).
/// التسجيل ينشئ وثيقة users/{uid} بحالة pending ولا يرى العضو أي بيانات قبل قبول المسؤول.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _register = false, _busy = false;

  Future<void> _submit() async {
    final email = _email.text.trim(), pass = _pass.text, name = _name.text.trim();
    if (email.isEmpty || pass.length < 6 || (_register && name.length < 2)) {
      toast(context, _register ? 'أدخل الاسم والبريد وكلمة مرور من 6 أحرف فأكثر' : 'أدخل البريد وكلمة المرور');
      return;
    }
    authNotice.value = null;
    setState(() => _busy = true);
    try {
      final auth = FirebaseAuth.instance;
      if (_register) {
        final c = await auth.createUserWithEmailAndPassword(email: email, password: pass);
        try {
          await c.user!.updateDisplayName(name);
        } catch (_) {}
        await FirebaseFirestore.instance.doc('users/${c.user!.uid}').set({
          'name': name,
          'contact': email,
          'status': 'pending',
          'ags': <String>[],
          'access': <String>[],
          'hidden': <String>[],
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        await auth.signInWithEmailAndPassword(email: email, password: pass);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) toast(context, _msg(e.code));
    } catch (_) {
      if (mounted) toast(context, 'تعذّر إتمام العملية. تحقق من الاتصال');
    }
    if (mounted) setState(() => _busy = false);
  }

  String _msg(String code) => switch (code) {
        'invalid-email' => 'صيغة البريد غير صحيحة',
        'email-already-in-use' => 'هذا البريد مسجّل مسبقًا',
        'weak-password' => 'كلمة المرور ضعيفة',
        'network-request-failed' => 'لا يوجد اتصال بالإنترنت',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => 'البريد أو كلمة المرور غير صحيحة',
        _ => 'تعذّرت العملية ($code)',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(_register ? 'تسجيل عضو جديد' : 'تسجيل الدخول',
                        style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                    ValueListenableBuilder<String?>(
                      valueListenable: authNotice,
                      builder: (context, msg, _) => msg == null
                          ? const SizedBox(height: 16)
                          : Container(
                              margin: const EdgeInsets.symmetric(vertical: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(msg,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                            ),
                    ),
                    if (_register) ...[
                      TextField(controller: _name, decoration: const InputDecoration(labelText: 'الاسم')),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _pass,
                      obscureText: true,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'كلمة المرور'),
                      onSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_register ? 'تسجيل' : 'دخول'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _register = !_register),
                      child: Text(_register ? 'لدي حساب. تسجيل الدخول' : 'عضو جديد؟ سجّل الآن'),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
