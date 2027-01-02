import 'package:cloud_firestore/cloud_firestore.dart';

class GroupMember {
  const GroupMember({
    required this.id,
    required this.name,
    this.email,
    this.isGuest = false,
  });

  final String id;
  final String name;
  final String? email;
  final bool isGuest;

  factory GroupMember.fromMap(String id, Map<String, dynamic> map) {
    return GroupMember(
      id: id,
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? (map['name'] as String).trim()
          : 'Membro',
      email: map['email'] as String?,
      isGuest: (map['isGuest'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {'name': name.trim(), 'email': email, 'isGuest': isGuest};
  }
}

class Group {
  const Group({
    required this.id,
    required this.name,
    required this.createdBy,
    required this.inviteCode,
    required this.memberIds,
    required this.members,
    this.description,
    this.createdAt,
    this.encEnabled = false,
    this.keyCheck,
  });

  final String id;
  final String name;
  final String? description;
  final String createdBy;
  final String inviteCode;
  final List<String> memberIds;
  final Map<String, GroupMember> members;
  final DateTime? createdAt;
  final bool encEnabled;
  final Map<String, dynamic>? keyCheck;

  List<GroupMember> get sortedMembers {
    final list = members.values.toList();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  List<GroupMember> get guestMembers =>
      sortedMembers.where((m) => m.isGuest).toList(growable: false);

  List<GroupMember> get realMembers =>
      sortedMembers.where((m) => !m.isGuest).toList(growable: false);

  String memberName(String memberId) => members[memberId]?.name ?? 'Membro';

  factory Group.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final rawMemberIds = (data['memberIds'] as List<dynamic>?) ?? const [];
    final rawMembers =
        (data['members'] as Map<String, dynamic>?) ?? const <String, dynamic>{};

    final parsedMembers = <String, GroupMember>{};
    for (final entry in rawMembers.entries) {
      if (entry.value is Map<String, dynamic>) {
        parsedMembers[entry.key] = GroupMember.fromMap(
          entry.key,
          entry.value as Map<String, dynamic>,
        );
      }
    }

    final createdAtRaw = data['createdAt'];
    final rawKeyCheck = data['keyCheck'];

    return Group(
      id: doc.id,
      name: (data['name'] as String?) ?? 'Grupo sem nome',
      description: data['description'] as String?,
      createdBy: (data['createdBy'] as String?) ?? '',
      inviteCode: (data['inviteCode'] as String?) ?? '',
      memberIds: rawMemberIds.map((e) => e.toString()).toList(growable: false),
      members: parsedMembers,
      createdAt: createdAtRaw is Timestamp ? createdAtRaw.toDate() : null,
      encEnabled: (data['encEnabled'] as bool?) ?? (rawKeyCheck is Map),
      keyCheck: rawKeyCheck is Map
          ? Map<String, dynamic>.from(rawKeyCheck)
          : null,
    );
  }
}
