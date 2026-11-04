import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/storage/token_storage.dart';
import '../data/vnpt_verification_repository.dart';
import '../models/vnpt_ekyc.dart';
import '../services/vnpt_selfie_capture.dart';

enum VnptPhase {
  loading,
  ready,
  capturing,
  verifying,
  complete,
  error,
  sessionEnded,
}

class VnptVerificationState {
  final VnptPhase phase;
  final VnptDocument? document;
  final VnptImage? selfie;
  final bool consent;
  final bool uncertain;
  final VnptVerificationResult? result;
  // The latest GET or POST decides approval. Scores/outcome never decide it.
  final String? latestDocumentStatus;
  final String? message;

  const VnptVerificationState({
    this.phase = VnptPhase.loading,
    this.document,
    this.selfie,
    this.consent = false,
    this.uncertain = false,
    this.result,
    this.latestDocumentStatus,
    this.message,
  });

  bool get busy =>
      phase == VnptPhase.loading ||
      phase == VnptPhase.capturing ||
      phase == VnptPhase.verifying;
  bool get canCapture =>
      phase == VnptPhase.ready &&
      document?.canVerify == true &&
      !uncertain &&
      result == null;
  bool get canSubmit => canCapture && selfie != null && consent;
  String? get documentStatus => latestDocumentStatus ?? document?.staffStatus;

  VnptVerificationState copyWith({
    VnptPhase? phase,
    VnptDocument? document,
    VnptImage? selfie,
    bool clearSelfie = false,
    bool? consent,
    bool? uncertain,
    VnptVerificationResult? result,
    String? latestDocumentStatus,
    String? message,
  }) => VnptVerificationState(
    phase: phase ?? this.phase,
    document: document ?? this.document,
    selfie: clearSelfie ? null : selfie ?? this.selfie,
    consent: consent ?? this.consent,
    uncertain: uncertain ?? this.uncertain,
    result: result ?? this.result,
    latestDocumentStatus: latestDocumentStatus ?? this.latestDocumentStatus,
    message: message,
  );
}

class VnptVerificationCubit extends Cubit<VnptVerificationState> {
  final String documentId;
  final VnptVerificationRepository _repository;
  final Future<VnptImage?> Function() _capture;
  late final StreamSubscription<void> _sessionChange;
  CancelToken _cancel = CancelToken();
  int _generation = 0;
  bool _sessionEnded = false;

  VnptVerificationCubit({
    required this.documentId,
    VnptVerificationRepository? repository,
    Future<VnptImage?> Function()? capture,
  }) : _repository = repository ?? VnptVerificationRepository(),
       _capture = capture ?? VnptSelfieCapture().capture,
       super(const VnptVerificationState()) {
    _sessionChange = TokenStorage.willChange.listen((_) {
      _generation++;
      _sessionEnded = true;
      _cancel.cancel();
      if (!isClosed) {
        emit(
          const VnptVerificationState(
            phase: VnptPhase.sessionEnded,
            message: 'Phiên đăng nhập đã thay đổi. Vui lòng mở lại hồ sơ.',
          ),
        );
      }
    });
  }

  bool _current(int generation, int session) =>
      !isClosed &&
      !_sessionEnded &&
      generation == _generation &&
      session == TokenStorage.generation &&
      !TokenStorage.isChanging;

  Future<void> load() async {
    if (_sessionEnded ||
        isClosed ||
        state.phase == VnptPhase.verifying ||
        state.phase == VnptPhase.capturing) {
      return;
    }
    final generation = ++_generation;
    final session = TokenStorage.generation;
    _cancel.cancel();
    _cancel = CancelToken();
    emit(state.copyWith(phase: VnptPhase.loading));
    try {
      final token = await TokenStorage.getToken();
      if (!_current(generation, session)) return;
      if (token == null) throw const VnptFailure('Vui lòng đăng nhập lại.');
      final document = await _repository.loadDocument(
        documentId: documentId,
        sessionToken: token,
        cancelToken: _cancel,
      );
      if (!_current(generation, session)) return;
      emit(
        state.copyWith(
          phase:
              document.automaticOutcome != null || state.result != null
                  ? VnptPhase.complete
                  : VnptPhase.ready,
          document: document,
          latestDocumentStatus: document.staffStatus,
          uncertain:
              document.automaticOutcome == null &&
              (state.uncertain ||
                  _repository.hasUnconfirmedAttempt(documentId)),
          clearSelfie: !document.canVerify,
        ),
      );
    } catch (error) {
      if (_current(generation, session)) {
        emit(
          state.copyWith(
            phase: VnptPhase.error,
            message:
                error is VnptFailure
                    ? error.message
                    : 'Không thể tải kết quả VNPT.',
          ),
        );
      }
    }
  }

  void setConsent(bool accepted) {
    if (state.canCapture) emit(state.copyWith(consent: accepted));
  }

  Future<void> captureSelfie() async {
    if (!_repository.enabled || !state.canCapture) return;
    final generation = ++_generation;
    final session = TokenStorage.generation;
    emit(state.copyWith(phase: VnptPhase.capturing));
    try {
      final selfie = await _capture();
      if (!_current(generation, session)) return;
      emit(
        state.copyWith(phase: VnptPhase.ready, selfie: selfie, consent: false),
      );
    } catch (error) {
      if (_current(generation, session)) {
        emit(
          state.copyWith(
            phase: VnptPhase.ready,
            message:
                error is VnptFailure
                    ? error.message
                    : 'Không thể chụp chân dung. Vui lòng kiểm tra quyền Camera trong Cài đặt ứng dụng.',
          ),
        );
      }
    }
  }

  Future<void> verify() async {
    if (!_repository.enabled || !state.canSubmit) return;
    final generation = ++_generation;
    final session = TokenStorage.generation;
    final selfie = state.selfie!;
    emit(state.copyWith(phase: VnptPhase.verifying));
    String? token;
    VnptVerificationResult? result;
    VnptFailure? failure;
    bool submitted = false;
    try {
      token = await TokenStorage.getToken();
      if (!_current(generation, session)) return;
      if (token == null) throw const VnptFailure('Vui lòng đăng nhập lại.');
      // Refresh the exact document before every attempt; never recreate CCCD.
      final document = await _repository.loadDocument(
        documentId: documentId,
        sessionToken: token,
        cancelToken: _cancel,
      );
      if (!_current(generation, session)) return;
      emit(
        state.copyWith(
          document: document,
          latestDocumentStatus: document.staffStatus,
        ),
      );
      if (!document.canVerify) {
        emit(
          state.copyWith(
            phase:
                document.automaticOutcome == null
                    ? VnptPhase.ready
                    : VnptPhase.complete,
            clearSelfie: true,
            consent: false,
            message:
                'Giấy tờ hiện không cần hoặc không thể gửi xác minh VNPT. Hãy xem kết quả đã lưu.',
          ),
        );
        return;
      }
      await _repository.validateStoredImages(
        document: document,
        sessionToken: token,
        cancelToken: _cancel,
      );
      if (!_current(generation, session)) return;
      submitted = true;
      result = await _repository.verify(
        documentId: documentId,
        selfie: selfie,
        sessionToken: token,
        cancelToken: _cancel,
      );
    } catch (error) {
      failure =
          error is VnptFailure
              ? error
              : VnptFailure(
                'Chưa xác định được kết quả VNPT. Hãy tải lại kết quả.',
                uncertain: submitted,
              );
    }
    if (!_current(generation, session)) return;
    // A POST, even one that timed out, is followed only by a read. Never retry it.
    VnptDocument? saved;
    if (submitted && token != null) {
      try {
        saved = await _repository.loadDocument(
          documentId: documentId,
          sessionToken: token,
          cancelToken: _cancel,
        );
      } catch (_) {
        // Keep the response or uncertain state when readback also fails.
      }
    }
    if (!_current(generation, session)) return;
    emit(
      state.copyWith(
        phase:
            saved?.automaticOutcome != null || result != null
                ? VnptPhase.complete
                : VnptPhase.ready,
        document: saved,
        result: result,
        latestDocumentStatus:
            saved?.staffStatus ?? result?.staffStatus ?? state.documentStatus,
        clearSelfie: submitted,
        consent: submitted ? false : state.consent,
        uncertain:
            saved?.automaticOutcome == null && (failure?.uncertain ?? false),
        message:
            failure?.message ??
            (submitted && saved == null
                ? 'Đã nhận phản hồi VNPT nhưng chưa tải lại được hồ sơ. Vui lòng tải lại kết quả.'
                : null),
      ),
    );
  }

  @override
  Future<void> close() async {
    _generation++;
    _cancel.cancel();
    await _sessionChange.cancel();
    // Release transient image references held by the active state.
    if (!isClosed) {
      emit(const VnptVerificationState(phase: VnptPhase.sessionEnded));
    }
    await super.close();
  }
}
