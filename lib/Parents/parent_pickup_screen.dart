import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../state/app_state.dart';
import 'parent_home_screen.dart' show ParentColors, ParentPageBackground;

/// Parent · Authorised pickup (मुलाला शाळेतून घ्यायला येणारी विश्वासू माणसं)
///
///  - Parent सांगतो कोण मुलाला घ्यायला येऊ शकतं: फोटो (गरजेचा), नाव, फोन, नातं
///  - यादी real-time दिसते; "Revoke" ने कोणाची परवानगी कधीही काढता येते
///  - जास्तीत जास्त 5 माणसं
///  - Data इथे साठतो:  students/{studentId}/pickups/{id}
///    (Teacher आणि Admin ला त्याच जागेवरून दिसेल — Firestore rules जोडल्यावर)
///  - Spark plan: Firebase Storage नाही, म्हणून लहान केलेला फोटो base64 म्हणून
///    document मध्येच ठेवतो (साधारण 30–100 KB).
class ParentPickupScreen extends StatefulWidget {
  const ParentPickupScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<ParentPickupScreen> createState() => _ParentPickupScreenState();
}

class _Pickup {
  _Pickup({
    required this.id,
    required this.name,
    required this.phone,
    required this.relation,
    required this.photo,
    required this.createdAt,
  });

  factory _Pickup.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final ts = m['createdAt'];
    return _Pickup(
      id: d.id,
      name: (m['name'] ?? '') as String,
      phone: (m['phone'] ?? '') as String,
      relation: (m['relation'] ?? '') as String,
      photo: (m['photo'] ?? '') as String,
      createdAt: ts is Timestamp ? ts.toDate() : null,
    );
  }

  final String id;
  final String name;
  final String phone;
  final String relation;
  final String photo; // 'data:image/jpeg;base64,...'
  final DateTime? createdAt;
}

/// 'data:image/jpeg;base64,XXXX' -> bytes (चुकीचं असेल तर null).
Uint8List? _photoBytes(String data) {
  if (data.isEmpty) return null;
  try {
    final comma = data.indexOf(',');
    final raw = comma < 0 ? data : data.substring(comma + 1);
    return base64Decode(raw);
  } catch (_) {
    return null;
  }
}

class _ParentPickupScreenState extends State<ParentPickupScreen> {
  static const int _maxPeople = 5;

  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;
  CollectionReference<Map<String, dynamic>>? _col;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final id = AppState.instance.child.id;
    if (id.isNotEmpty) {
      _col = FirebaseFirestore.instance
          .collection('students')
          .doc(id)
          .collection('pickups');
      _stream = _col!.orderBy('createdAt').snapshots();
    }
  }

  // ---------------------------------------------------------------
  // ACTIONS
  // ---------------------------------------------------------------
  Future<void> _add(List<_Pickup> existing) async {
    final col = _col;
    if (col == null || _busy) return;

    final result = await showModalBottomSheet<_NewPickup>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddPickupSheet(
        existingPhones: existing.map((e) => e.phone).toSet(),
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final app = AppState.instance;
      final classId =
      app.child.classId.isNotEmpty ? app.child.classId : app.classId;
      await col.add({
        'name': result.name,
        'phone': result.phone,
        'relation': result.relation,
        'photo': result.photo,
        'studentId': app.child.id,
        'studentName': app.child.name,
        'classId': classId,
        'addedBy': app.uid,
        'addedByName': app.child.parentName,
        'status': 'active',
        'createdAt': Timestamp.now(),
      });
      if (!mounted) return;
      _snack('${result.name} can now pick up ${_childFirstName()}.');
    } catch (e) {
      if (!mounted) return;
      _snack('Could not save. Please check your internet and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(_Pickup p) async {
    final col = _col;
    if (col == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Revoke access?',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '${p.name} will no longer be allowed to pick up '
              '${_childFirstName()}. The school staff will see this change.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: ParentColors.danger),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await col.doc(p.id).delete();
      if (!mounted) return;
      _snack('Access removed for ${p.name}.');
    } catch (_) {
      if (!mounted) return;
      _snack('Could not remove. Please try again.');
    }
  }

  void _showPhoto(_Pickup p) {
    final bytes = _photoBytes(p.photo);
    if (bytes == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: InteractiveViewer(
                  child: Image.memory(bytes, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                p.name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: ParentColors.dark,
                ),
              ),
              Text(
                p.relation,
                style: const TextStyle(
                  fontSize: 12,
                  color: ParentColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _childFirstName() {
    final n = AppState.instance.child.name.trim();
    if (n.isEmpty) return 'your child';
    return n.split(' ').first;
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  // ---------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return ParentPageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              _header(),
              Expanded(child: _body()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final childName = AppState.instance.child.name;
    final className = AppState.instance.child.className;
    final sub = [
      if (childName.isNotEmpty) childName,
      if (className.isNotEmpty) className,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Row(
        children: [
          GestureDetector(
            onTap: widget.onBack ?? () => Navigator.maybePop(context),
            behavior: HitTestBehavior.opaque,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: ParentColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x142B8FDB),
                    blurRadius: 8,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 15,
                color: ParentColors.dark,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Authorised pickup',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: ParentColors.muted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final stream = _stream;
    if (stream == null) {
      return _message(
        Icons.child_care_rounded,
        'No child is linked to this account yet.',
      );
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) {
          final denied = snap.error is FirebaseException &&
              (snap.error as FirebaseException).code == 'permission-denied';
          return _message(
            Icons.lock_outline_rounded,
            denied
                ? 'This feature is not enabled yet. Please ask the school to '
                'turn it on.'
                : 'Could not load the list. Please try again.',
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = [for (final d in snap.data!.docs) _Pickup.fromDoc(d)];
        final full = list.length >= _maxPeople;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            _infoCard(),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Authorised people',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: ParentColors.dark,
                    ),
                  ),
                ),
                Text(
                  '${list.length} / $_maxPeople',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: ParentColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (list.isEmpty)
              _emptyCard()
            else
              for (final p in list) _personCard(p),
            const SizedBox(height: 8),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: (full || _busy) ? null : () => _add(list),
                icon: _busy
                    ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
                    : const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(
                  full ? 'Limit reached ($_maxPeople)' : 'Add authorised person',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: ParentColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: ParentColors.tintStrong,
                  disabledForegroundColor: ParentColors.muted,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'By adding a person, you authorise them to pick up '
                    '${_childFirstName()} from school. You can revoke access '
                    'at any time.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10.5,
                  height: 1.4,
                  color: ParentColors.muted,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------
  // PIECES
  // ---------------------------------------------------------------
  BoxDecoration get _cardDeco => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: ParentColors.border),
  );

  Widget _infoCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: ParentColors.tint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.verified_user_rounded,
              size: 19,
              color: ParentColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Only the people listed here can collect ${_childFirstName()} '
                  'from school. The class teacher and school admin can see '
                  'their photo and details to check at pickup time.',
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: ParentColors.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyCard() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      decoration: _cardDeco,
      child: const Column(
        children: [
          Icon(Icons.groups_rounded, size: 34, color: ParentColors.muted),
          SizedBox(height: 8),
          Text(
            'No one added yet',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: ParentColors.dark,
            ),
          ),
          SizedBox(height: 3),
          Text(
            'Add a grandparent, relative or family friend\nwho may collect your child.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1.4,
              color: ParentColors.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _personCard(_Pickup p) {
    final bytes = _photoBytes(p.photo);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: _cardDeco,
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _showPhoto(p),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: 58,
                height: 58,
                color: ParentColors.tint,
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.cover)
                    : const Icon(
                  Icons.person_rounded,
                  color: ParentColors.primary,
                  size: 28,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: ParentColors.tint,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        p.relation,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: ParentColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.call_rounded,
                        size: 12, color: ParentColors.muted),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        p.phone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: ParentColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (p.createdAt != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Added ${AppState.shortDate(p.createdAt!)}',
                    style: const TextStyle(
                      fontSize: 10,
                      color: ParentColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: () => _revoke(p),
            style: TextButton.styleFrom(
              foregroundColor: ParentColors.danger,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Revoke',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(IconData icon, String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 38, color: ParentColors.muted),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: ParentColors.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================================
// ADD PERSON — bottom sheet form
// =====================================================================
class _NewPickup {
  const _NewPickup(this.name, this.phone, this.relation, this.photo);

  final String name;
  final String phone;
  final String relation;
  final String photo;
}

class _AddPickupSheet extends StatefulWidget {
  const _AddPickupSheet({required this.existingPhones});

  final Set<String> existingPhones;

  @override
  State<_AddPickupSheet> createState() => _AddPickupSheetState();
}

class _AddPickupSheetState extends State<_AddPickupSheet> {
  static const List<String> _relations = [
    'Mother',
    'Father',
    'Grandfather',
    'Grandmother',
    'Uncle',
    'Aunt',
    'Brother',
    'Sister',
    'Family friend',
    'Neighbour',
    'Driver',
    'Other',
  ];

  /// फोटो साधारण यापेक्षा मोठा नको (Firestore document 1 MB मर्यादा).
  static const int _maxPhotoBytes = 160 * 1024;

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String? _relation;
  String _photo = '';
  bool _photoMissing = false;
  String _photoMsg = '';

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded,
                  color: ParentColors.primary),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded,
                  color: ParentColors.primary),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (src == null) return;

    try {
      final x = await ImagePicker().pickImage(
        source: src,
        maxWidth: 480,
        maxHeight: 480,
        imageQuality: 60,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      if (bytes.length > _maxPhotoBytes) {
        setState(() =>
        _photoMsg = 'Photo is too large. Please choose a smaller photo.');
        return;
      }
      setState(() {
        _photo = 'data:image/jpeg;base64,${base64Encode(bytes)}';
        _photoMissing = false;
        _photoMsg = '';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _photoMsg = 'Could not open the photo. Please try again.');
    }
  }

  void _submit() {
    final formOk = _form.currentState?.validate() ?? false;
    final hasPhoto = _photo.isNotEmpty;
    if (!hasPhoto) setState(() => _photoMissing = true);
    if (!formOk || !hasPhoto) return;
    Navigator.pop(
      context,
      _NewPickup(_name.text.trim(), _phone.text.trim(), _relation!, _photo),
    );
  }

  InputDecoration _deco(String hint, IconData icon) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: ParentColors.muted),
      filled: true,
      fillColor: ParentColors.tint,
      suffixIcon: Icon(icon, size: 19, color: ParentColors.muted),
      counterText: '',
      contentPadding:
      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(ParentColors.primary),
      errorBorder: border(ParentColors.danger),
      focusedErrorBorder: border(ParentColors.danger),
    );
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6, top: 14),
    child: Text(
      t,
      style: const TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.6,
        color: ParentColors.dark,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bytes = _photoBytes(_photo);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ParentColors.border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Add authorised person',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 16),
                // ----- photo -----
                Center(
                  child: GestureDetector(
                    onTap: _choosePhoto,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 110,
                          height: 110,
                          decoration: BoxDecoration(
                            color: ParentColors.tint,
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: _photoMissing
                                  ? ParentColors.danger
                                  : ParentColors.border,
                              width: _photoMissing ? 2 : 1.4,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: bytes != null
                              ? Image.memory(bytes, fit: BoxFit.cover)
                              : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo_rounded,
                                  size: 32, color: ParentColors.primary),
                              SizedBox(height: 6),
                              Text(
                                'UPLOAD PHOTO',
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                  color: ParentColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          right: -6,
                          bottom: -6,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: ParentColors.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const Icon(Icons.edit_rounded,
                                size: 15, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: Text(
                    _photoMsg.isNotEmpty
                        ? _photoMsg
                        : (_photoMissing
                        ? 'Photo is required — a clear photo helps our staff '
                        'identify authorised persons quickly.'
                        : 'A clear face photo helps our staff identify '
                        'this person at pickup.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: (_photoMissing || _photoMsg.isNotEmpty)
                          ? ParentColors.danger
                          : ParentColors.muted,
                    ),
                  ),
                ),
                // ----- fields -----
                _label('FULL NAME'),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  maxLength: 60,
                  decoration: _deco('e.g. Grandma Sarah', Icons.person_outline),
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'Please enter the full name'
                      : null,
                ),
                _label('PHONE NUMBER'),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  maxLength: 10,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _deco('10-digit mobile number', Icons.call_outlined),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.length != 10) return 'Enter a 10-digit phone number';
                    if (widget.existingPhones.contains(t)) {
                      return 'This number is already added';
                    }
                    return null;
                  },
                ),
                _label('RELATION TO CHILD'),
                DropdownButtonFormField<String>(
                  initialValue: _relation,
                  isExpanded: true,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded,
                      color: ParentColors.muted),
                  decoration: _deco('Select relation', Icons.arrow_drop_down)
                      .copyWith(suffixIcon: null),
                  items: [
                    for (final r in _relations)
                      DropdownMenuItem(value: r, child: Text(r)),
                  ],
                  onChanged: (v) => setState(() => _relation = v),
                  validator: (v) => v == null ? 'Please select a relation' : null,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ParentColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Save person',
                      style:
                      TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}