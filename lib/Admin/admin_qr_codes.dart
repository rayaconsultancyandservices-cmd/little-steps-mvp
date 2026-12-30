import 'package:flutter/material.dart';

import '../qr/qr_widgets.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// QR Codes: text / audio / video जोडून QR तयार करा आणि share करा.
/// Admin ला सर्व QR दिसतात (teachers नी बनवलेले सुद्धा).
class AdminQrCodesScreen extends StatelessWidget {
  const AdminQrCodesScreen({super.key});

  void _create(BuildContext context) {
    final s = AdminState.instance;
    openQrCreator(
      context,
      accent: AdminColors.primary,
      creator: QrCreator(
        uid: s.uid,
        name: s.adminName,
        role: 'admin',
        schoolName: s.schoolName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'QR Codes',
      subtitle:
          'Add text, audio or video, turn it into a QR code and share it',
      actions: [
        FilledButton.icon(
          style: adminPrimaryButton(),
          onPressed: () => _create(context),
          icon: const Icon(Icons.qr_code_2_rounded),
          label: const Text('Create QR'),
        ),
      ],
      child: QrLibrary(
        accent: AdminColors.primary,
        showCreator: true,
        shrinkWrap: true,
        onCreate: () => _create(context),
      ),
    );
  }
}
