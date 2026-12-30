import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';

/// Teacher: एका student ची Admin ने भरलेली सर्व माहिती (फक्त पाहण्यासाठी).
class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({super.key, required this.studentId});

  final String studentId;

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  // Live stream: Admin ने बदल केला की screen लगेच बदलते.
  late final _stream = FirebaseFirestore.instance
      .collection('students')
      .doc(widget.studentId)
      .snapshots();

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _date(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  ImageProvider? _photo(String data) {
    if (data.isEmpty) return null;
    try {
      return MemoryImage(base64Decode(data));
    } catch (_) {
      return null;
    }
  }

  /// Phone चा dialer number भरलेल्या स्थितीत उघडतो.
  Future<void> _call(String phone) async {
    var ok = false;
    try {
      ok = await launchUrl(
        Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), '')),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not open the dialer. Number: $phone',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F8),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new, size: 17),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Student Profile',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            Text(
              AppState.instance.className,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w400,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) {
              return _message('Could not load this student.');
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snap.data!.data();
            if (data == null) return _message('Student not found.');
            return _profile(ChildInfo.fromMap(snap.data!.id, data), data);
          },
        ),
      ),
    );
  }

  Widget _message(String text) =>
      Center(child: Text(text, style: const TextStyle(fontSize: 13)));

  Widget _profile(ChildInfo c, Map<String, dynamic> data) {
    // dob save नसेल तर model मधली default तारीख दाखवायची नाही.
    final hasDob = data['dob'] != null;
    final phones = c.contacts.where((p) => p.phone.isNotEmpty).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _header(
          c,
          (data['profilePhoto'] ?? '').toString(),
          hasDob ? c.ageLabel(DateTime.now()) : '',
        ),
        if (c.allergyNote.trim().isNotEmpty) _allergyAlert(c.allergyNote),
        _section('Personal information', [
          _row(Icons.wc_rounded, 'Gender', c.gender),
          _row(
            Icons.cake_outlined,
            'Date of birth',
            hasDob ? _date(c.dob) : '',
          ),
          _row(
            Icons.medical_information_outlined,
            'Allergy / medical note',
            c.allergyNote,
          ),
        ]),
        _section('Parent / Guardian', [
          _row(Icons.person_outline_rounded, 'Name', c.parentName),
          if (phones.isEmpty) _row(Icons.phone_outlined, 'Mobile number', ''),
          for (final p in phones)
            _row(
              Icons.phone_outlined,
              p.relation.isEmpty
                  ? 'Mobile number'
                  : 'Mobile number (${p.relation})',
              p.phone,
              trailing: _callIcon(p.phone),
            ),
          _row(Icons.mail_outline_rounded, 'Email', c.parentEmail),
        ]),
        _section('Pickup', [
          _row(Icons.directions_walk_rounded, 'Pickup note', c.pickupNote),
        ]),
      ],
    );
  }

  /// पांढऱ्या card वर गोल फोटो आणि खाली नाव + मुख्य माहिती.
  Widget _header(ChildInfo c, String photoData, String age) {
    final photo = _photo(photoData);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          GestureDetector(
            // फोटोवर tap केल्यावर मोठा दिसतो.
            onTap: photo == null ? null : () => _showPhoto(photo),
            child: CircleAvatar(
              radius: 46,
              backgroundColor: AppColors.primaryLight,
              backgroundImage: photo,
              child: photo == null
                  ? Text(
                c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            c.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Class ${c.className}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: AppColors.border),
          ),
          Row(
            children: [
              _stat('Roll no.', '${c.rollNo}'),
              _stat('Age', age),
              _stat('Blood group', c.bloodGroup),
            ],
          ),
        ],
      ),
    );
  }

  void _showPhoto(ImageProvider photo) {
    showDialog<void>(
      context: context,
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: Dialog(
          clipBehavior: Clip.antiAlias,
          child: Image(image: photo, fit: BoxFit.contain),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value.trim().isEmpty ? '-' : value,
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 10.5),
          ),
        ],
      ),
    );
  }

  /// Allergy असेल तर teacher ला वरच लगेच दिसावी.
  Widget _allergyAlert(String note) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.redLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFB3261E),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Health alert: $note',
              style: const TextStyle(
                color: Color(0xFFB3261E),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  Widget _section(String title, List<Widget> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Text(
            title,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: _cardDecoration(),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 32, color: AppColors.border),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(IconData icon, String label, String value, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primary, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value.trim().isEmpty ? 'Not added' : value,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _callIcon(String phone) {
    return IconButton.filled(
      tooltip: 'Call parent',
      style: IconButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      onPressed: () => _call(phone),
      icon: const Icon(Icons.call_rounded, size: 18),
    );
  }
}