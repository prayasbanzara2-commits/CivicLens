import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/hazard_report_draft.dart';

abstract class HazardReportRepository {
  Future<String> submitReport({
    required String userId,
    required HazardReportDraft draft,
  });
}

class FirestoreHazardReportRepository implements HazardReportRepository {
  FirestoreHazardReportRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<String> submitReport({
    required String userId,
    required HazardReportDraft draft,
  }) async {
    final doc = await _db
        .collection('hazard_reports')
        .add(draft.toFirestoreMap(userId));
    return doc.id;
  }
}
