import 'package:flutter/material.dart';

import '../qr/qr_widgets.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';

/// Teacher app: स्वतःचे QR codes (text / audio / video) तयार करा आणि share करा.
class QrCodesScreen extends StatelessWidget {
  const QrCodesScreen({super.key});

  static const Color _dark = Color(0xFF183B45);

  void _create(BuildContext context) {
    final s = AppState.instance;
    openQrCreator(
      context,
      accent: AppColors.primary,
      creator: QrCreator(
        uid: s.uid,
        name: s.teacherName,
        role: 'teacher',
        schoolName: s.schoolName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = AppState.instance.uid;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'QR Codes',
          style: TextStyle(fontWeight: FontWeight.w800, color: _dark),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: () => _create(context),
        icon: const Icon(Icons.qr_code_2_rounded),
        label: const Text('Create QR'),
      ),
      body: uid.isEmpty
          ? const Center(child: Text('Please sign in again.'))
          : QrLibrary(
              ownerUid: uid,
              accent: AppColors.primary,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              onCreate: () => _create(context),
            ),
    );
  }
}
