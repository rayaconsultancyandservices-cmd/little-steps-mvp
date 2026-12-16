import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../state/app_state.dart';
import 'parent_attendance_screen.dart' show box, parentPage;
import 'parent_home_screen.dart' show ParentColors;

/// students/{studentId}/pickups. तुमच्या database मध्ये वेगळं नाव असेल तर इथे बदला.
CollectionReference<Map<String, dynamic>> pickups() => FirebaseFirestore.instance
    .collection('students')
    .doc(AppState.instance.child.id)
    .collection('pickups');

/// Photo कोणत्याही format मध्ये असू शकतो:
///  - 'data:image/jpeg;base64,....' (data URI)
///  - फक्त base64 text
///  - http(s) link
/// चुकीचा / खराब photo असेल तर crash होत नाही, `null` येतो (मग icon दिसतो).
ImageProvider? pickupPhotoProvider(Object? value) {
  final v = (value ?? '').toString().trim();
  if (v.isEmpty) return null;
  try {
    if (v.startsWith('http://') || v.startsWith('https://')) {
      return NetworkImage(v);
    }
    if (v.startsWith('data:')) {
      return MemoryImage(UriData.parse(v).contentAsBytes());
    }
    return MemoryImage(base64Decode(v));
  } catch (_) {
    return null;
  }
}

String _pickupDate(Object? value) {
  if (value is Timestamp) return AppState.shortDate(value.toDate());
  return 'recently';
}

class ParentPickupScreen extends StatefulWidget {
  const ParentPickupScreen({super.key});
  @override
  State<ParentPickupScreen> createState() => _State();
}

class _State extends State<ParentPickupScreen> {
  static const maxPeople = 5;
  final stream = pickups().snapshots();

  Future<void> revoke(DocumentSnapshot<Map<String, dynamic>> d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Revoke ${d.data()?['name']}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Revoke')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await d.reference.delete();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not revoke: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = AppState.instance.child;
    return StreamBuilder(
      stream: stream,
      builder: (context, snap) {
        final docs = snap.data?.docs ?? [];
        return parentPage(context, 'Authorised pickup', '${child.name} · ${child.className}', [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
                border: Border.all(color: ParentColors.border)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(
                  color: ParentColors.tint, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.verified_user_rounded, color: ParentColors.primary, size: 20)),
              const SizedBox(width: 11),
              Expanded(child: Text(
                  'Only the people listed here can collect ${child.firstName} from school. The class teacher and school admin can see their photo and details to check at pickup time.',
                  style: const TextStyle(fontSize: 11, height: 1.5, color: ParentColors.muted))),
            ]),
          ),
          const SizedBox(height: 14),
          Text('Authorised people   ${docs.length} / $maxPeople',
              style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          if (snap.hasError) const Text('Could not load. Check Firestore rules.'),
          for (final d in docs)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ParentColors.border)),
              child: Row(children: [
                Builder(builder: (_) {
                  final img = pickupPhotoProvider(d.data()['photo']);
                  return CircleAvatar(radius: 28, backgroundColor: ParentColors.tint,
                      backgroundImage: img, child: img == null
                          ? const Icon(Icons.person, color: ParentColors.primary) : null);
                }),
                const SizedBox(width: 11),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d.data()['name']}', style: const TextStyle(fontSize: 13,
                      fontWeight: FontWeight.w900, color: ParentColors.dark)),
                  const SizedBox(height: 5),
                  Row(children: [
                    Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: ParentColors.tint, borderRadius: BorderRadius.circular(12)),
                        child: Text('${d.data()['relation']}', style: const TextStyle(fontSize: 9,
                            color: ParentColors.primary, fontWeight: FontWeight.w800))),
                    const SizedBox(width: 6),
                    Flexible(child: Text('${d.data()['phone']}', style: const TextStyle(
                        fontSize: 10, color: ParentColors.muted))),
                  ]),
                  const SizedBox(height: 4),
                  Text('Added ${_pickupDate(d.data()['createdAt'])}',
                      style: const TextStyle(fontSize: 9, color: ParentColors.muted)),
                ])),
                TextButton(onPressed: () => revoke(d),
                    child: const Text('Revoke', style: TextStyle(color: ParentColors.danger,
                        fontWeight: FontWeight.w800, fontSize: 11))),
              ]),
            ),
          const SizedBox(height: 8),
          const SizedBox(height: 10),
          SizedBox(height: 50, child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: ParentColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: !snap.hasData || docs.length >= maxPeople
                ? null
                : () => showModalBottomSheet<void>(
                context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
                builder: (_) => const _AddSheet()),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add authorised person', style: TextStyle(fontWeight: FontWeight.w900)),
          )),
          const SizedBox(height: 12),
          const Text('By adding a person, you authorise them to pick up your child from school. You can revoke access at any time.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 10, height: 1.45, color: ParentColors.muted)),
        ]);
      },
    );
  }
}

Widget _fieldLabel(String text) => Padding(
  padding: const EdgeInsets.only(left: 2, bottom: 7),
  child: Text(text, style: const TextStyle(fontSize: 9, letterSpacing: .5,
      fontWeight: FontWeight.w900, color: ParentColors.dark)),
);

InputDecoration _pickupInput(String hint, IconData icon) => InputDecoration(
  hintText: hint, hintStyle: const TextStyle(fontSize: 12, color: ParentColors.muted),
  prefixIcon: Icon(icon, size: 18, color: ParentColors.muted),
  filled: true, fillColor: ParentColors.tint,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: ParentColors.primary, width: 1.3)),
);

class _AddSheet extends StatefulWidget {
  const _AddSheet();
  @override
  State<_AddSheet> createState() => _AddState();
}

class _AddState extends State<_AddSheet> {
  final name = TextEditingController();
  final phone = TextEditingController();
  String? relation;
  String photo = '';
  String error = '';
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> pickPhoto() async {
    final source = await showDialog<ImageSource>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Photo'), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(c, ImageSource.camera), child: const Text('Camera')),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, ImageSource.gallery), child: const Text('Gallery')),
      ]),
    );
    if (source == null) return;
    // लहान photo: Firestore document मध्येच base64 म्हणून (Storage लागत नाही).
    final file = await ImagePicker().pickImage(source: source, maxWidth: 320, maxHeight: 320, imageQuality: 60);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => photo = base64Encode(bytes));
  }

  Future<void> save() async {
    if (photo.isEmpty ||
        name.text.trim().isEmpty ||
        !RegExp(r'^\d{10}$').hasMatch(phone.text.trim()) ||
        relation == null) {
      setState(() => error = 'Add photo, name, 10-digit phone and relation.');
      return;
    }
    setState(() => saving = true);
    try {
      await pickups().add({
        'name': name.text.trim(),
        'phone': phone.text.trim(),
        'relation': relation,
        'photo': photo,
        // Firestore rules ला हे fields लागतात (create नियम).
        'studentId': AppState.instance.child.id,
        'studentName': AppState.instance.child.name,
        'classId': AppState.instance.child.classId,
        'addedBy': AppState.instance.uid,
        'status': 'active',
        'createdAt': Timestamp.now(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Could not save: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 10, 20, 22 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Container(width: 42, height: 4,
            decoration: BoxDecoration(color: ParentColors.border, borderRadius: BorderRadius.circular(8)))),
        const SizedBox(height: 18),
        const Text('Add authorised person', style: TextStyle(fontWeight: FontWeight.w900,
            fontSize: 16, color: ParentColors.dark)),
        const SizedBox(height: 18),
        Center(child: GestureDetector(
          onTap: pickPhoto,
          child: Container(width: 104, height: 104,
            decoration: BoxDecoration(color: ParentColors.tint, borderRadius: BorderRadius.circular(24),
                border: Border.all(color: ParentColors.border)),
            child: Stack(alignment: Alignment.center, children: [
              if (pickupPhotoProvider(photo) != null)
                ClipRRect(borderRadius: BorderRadius.circular(23),
                    child: Image(image: pickupPhotoProvider(photo)!, width: 104, height: 104, fit: BoxFit.cover))
              else const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add_a_photo_rounded, size: 32, color: ParentColors.primary),
                SizedBox(height: 5),
                Text('UPLOAD PHOTO', style: TextStyle(fontSize: 8, letterSpacing: 1,
                    color: ParentColors.muted, fontWeight: FontWeight.w900)),
              ]),
              Positioned(right: 0, bottom: 0, child: Container(width: 30, height: 30,
                  decoration: const BoxDecoration(color: ParentColors.primary, shape: BoxShape.circle),
                  child: const Icon(Icons.edit, color: Colors.white, size: 15))),
            ]),
          ),
        )),
        const SizedBox(height: 9),
        const Text('A clear face photo helps our staff identify this person at pickup.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: ParentColors.muted)),
        const SizedBox(height: 18),
        _fieldLabel('FULL NAME'),
        TextField(controller: name, textCapitalization: TextCapitalization.words,
            decoration: _pickupInput('e.g. Grandma Sarah', Icons.person_outline_rounded)),
        const SizedBox(height: 14),
        _fieldLabel('PHONE NUMBER'),
        TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 10,
            decoration: _pickupInput('10-digit mobile number', Icons.call_outlined).copyWith(counterText: '')),
        const SizedBox(height: 14),
        _fieldLabel('RELATION TO CHILD'),
        DropdownButtonFormField<String>(
          value: relation, decoration: _pickupInput('Select relation', Icons.keyboard_arrow_down_rounded),
          items: [for (final r in ['Father', 'Mother', 'Grandparent', 'Uncle', 'Aunt', 'Sibling', 'Driver', 'Other'])
            DropdownMenuItem(value: r, child: Text(r))],
          onChanged: (v) => setState(() => relation = v),
        ),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10),
            child: Text(error, style: const TextStyle(color: ParentColors.danger, fontSize: 11))),
        const SizedBox(height: 18),
        SizedBox(height: 50, child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ParentColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: saving ? null : save,
          child: Text(saving ? 'Saving...' : 'Save person',
              style: const TextStyle(fontWeight: FontWeight.w900)),
        )),
      ]),
    ),
  );
}