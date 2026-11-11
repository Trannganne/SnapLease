// Offline API fixture only; production hours always come from the backend.
Map<String, dynamic> workingHoursFixture(
  String branchId, {
  String opening = '00:00:00',
  String closing = '23:59:00',
}) => {
  'muiGio': 'Asia/Ho_Chi_Minh',
  'cauHinhCoDinh': true,
  'tuan': [
    for (var day = 0; day < 7; day++)
      {
        'maCuaHang': branchId,
        'ngayTrongTuan': day,
        'gioMoCua': opening,
        'gioDongCua': closing,
      },
  ],
  'ngoaiLe': <Object>[],
};
