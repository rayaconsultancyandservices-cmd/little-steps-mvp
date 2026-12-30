import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/page_app_bar.dart';

/// Teacher: आपल्या class मधील सर्व students ची list.
class MyStudentsScreen extends StatefulWidget {
  const MyStudentsScreen({super.key});

  @override
  State<MyStudentsScreen> createState() => _MyStudentsScreenState();
}

class _MyStudentsScreenState extends State<MyStudentsScreen> {
  String _query = '';

  // profilePhoto सुद्धा हवा म्हणून थेट Firestore मधून वाचतो.
  final _stream = FirebaseFirestore.instance
      .collection('students')
      .where('classId', isEqualTo: AppState.instance.classId)
      .snapshots();

  ImageProvider? _photo(String data) {
    if (data.isEmpty) return null;
    try {
      return MemoryImage(base64Decode(data));
    } catch (_) {
      return null;
    }
  }

  Future<void> _call(String phone) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: phone));
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open the dialer. Number: $phone')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F8),
      appBar: buildPageAppBar(
        title: 'My Students',
        subtitle: AppState.instance.className,
        onBack: () => Navigator.pop(context),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('Could not load students.'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final all = [
            for (final d in snap.data!.docs)
              (
              child: ChildInfo.fromMap(d.id, d.data()),
              photo: (d.data()['profilePhoto'] ?? '').toString(),
              ),
          ]..sort((a, b) => a.child.rollNo.compareTo(b.child.rollNo));

          final list = all
              .where((s) => s.child.name.toLowerCase().contains(_query))
              .toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: 'Search student by name...',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Text(
                'Total students: ${all.length}',
                style: const TextStyle(color: AppColors.muted),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('No students found'))
                    : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  itemBuilder: (context, i) =>
                      _card(list[i].child, list[i].photo),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _card(ChildInfo c, String photoData) {
    final photo = _photo(photoData);
    final phone = c.contacts.isEmpty ? '' : c.contacts.first.phone;

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        shape: const Border(),
        leading: CircleAvatar(
          backgroundColor: AppColors.primaryLight,
          backgroundImage: photo,
          child: photo == null
              ? Text(c.name.isEmpty ? '?' : c.name[0].toUpperCase())
              : null,
        ),
        title: Text(
          c.name,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text('Roll no: ${c.rollNo}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          _info('Parent', c.parentName),
          _info('Phone', phone),
          _info('Blood group', c.bloodGroup),
          _info('Allergy / medical', c.allergyNote),
          _info('Pickup note', c.pickupNote),
          if (phone.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                onPressed: () => _call(phone),
                icon: const Icon(Icons.call, size: 18),
                label: const Text('Call parent'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _info(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Expanded(child: Text(value.isEmpty ? '-' : value)),
        ],
      ),
    );
  }
}