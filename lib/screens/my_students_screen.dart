import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'student_profile_screen.dart';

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

  @override
  Widget build(BuildContext context) {
    // StreamBuilder बाहेर आहे, म्हणून header आणि list दोघांना तोच data मिळतो.
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        return Scaffold(
          backgroundColor: const Color(0xFFF4F7F8),
          // Data येईपर्यंत total null असतो, त्यामुळे चुकीचं "0" दिसत नाही.
          appBar: _appBar(snap.data?.docs.length),
          body: SafeArea(top: false, child: _body(snap)),
        );
      },
    );
  }

  Widget _body(AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
    if (snap.hasError) {
      return const Center(
        child: Text('Could not load students.', style: TextStyle(fontSize: 13)),
      );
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search student by name...',
              hintStyle: const TextStyle(fontSize: 13, color: AppColors.muted),
              prefixIcon: const Icon(
                Icons.search,
                size: 20,
                color: AppColors.primary,
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              enabledBorder: _border(AppColors.border),
              focusedBorder: _border(AppColors.primary),
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(
            child: Text(
              'No students found',
              style: TextStyle(fontSize: 13),
            ),
          )
              : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (context, i) =>
                _card(list[i].child, list[i].photo),
          ),
        ),
      ],
    );
  }

  AppBar _appBar(int? total) {
    return AppBar(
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
            'My Students',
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
      actions: [
        if (total != null)
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                total == 1 ? '1 student' : '$total students',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: color),
  );

  Widget _card(ChildInfo c, String photoData) {
    final photo = _photo(photoData);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey(c.id),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 6,
          ),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StudentProfileScreen(studentId: c.id),
            ),
          ),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: AppColors.primaryLight,
            backgroundImage: photo,
            child: photo == null
                ? Text(
              c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            )
                : null,
          ),
          title: Text(
            c.name,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            'Roll no. ${c.rollNo}',
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.muted,
          ),
        ),
      ),
    );
  }
}