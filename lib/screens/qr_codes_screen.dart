import 'package:flutter/material.dart';

import '../qr/qr_widgets.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/page_app_bar.dart';

/// Teacher app: स्वतःचे QR codes (text / audio / video) तयार करा आणि share करा.
class QrCodesScreen extends StatelessWidget {
  const QrCodesScreen({super.key});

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
      // Class Learning सारखाच cream header.
      appBar: buildPageAppBar(
        title: 'QR Codes',
        onBack: () => Navigator.of(context).pop(),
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