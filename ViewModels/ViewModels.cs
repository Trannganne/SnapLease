using RentalCamera.Models;
namespace RentalCamera.ViewModels;
public class CocChoXacNhanVM { public string MaHopDong{get;set;}=""; public string KhachHang{get;set;}=""; public string PhuongThuc{get;set;}=""; public decimal SoTien{get;set;} }
public class PhanBoDongMayVM { public string MaDongMay{get;set;}=""; public string TenDongMay{get;set;}=""; public int SoLuong{get;set;} public decimal DonGiaNgay{get;set;} public string? Anh{get;set;} }
public class PhanTrangVM { public int Trang{get;set;} public int KichThuoc{get;set;} public int Tong{get;set;} public int SoTrang{get;set;} public int BoQua => (Trang-1)*KichThuoc; }
public class DashboardVM {
 public int DangThue {get;set;} public int TongThietBi {get;set;} public int DonHomNay {get;set;} public decimal DoanhThuThang {get;set;}
 public Dictionary<string,int> TrangThai {get;set;}=new(); public List<(string Ten,int Luot)> PhoBien {get;set;}=new();
 public List<HopDong> LichHomNay {get;set;}=new(); public List<HopDong> DonGanDay {get;set;}=new();
 public List<HopDong> LichSapToi {get;set;}=new(); public Dictionary<string,int> ViecCanXuLy {get;set;}=new();
 public List<decimal> DoanhThuTheoThang {get;set;}=new(); public int NamBaoCao {get;set;}
}
public class DeviceVM { public List<ThietBi> Items{get;set;}=new(); public List<DanhMuc> DanhMuc{get;set;}=new(); public List<ThuongHieu> ThuongHieu{get;set;}=new(); public Dictionary<string,string> Anh{get;set;}=new(); }
public class OrderVM { public List<GioHang> GioHang{get;set;}=new(); public List<HopDong> HopDong{get;set;}=new(); }
public class ReportVM { public decimal DoanhThu{get;set;} public int DonThanhCong{get;set;} public int TongThietBi{get;set;} public decimal TyLeLapDay{get;set;} public Dictionary<string,decimal> DoanhThuTheoLoai{get;set;}=new(); public Dictionary<string,int> TinhTrangThietBi{get;set;}=new(); public Dictionary<string,int> DonTheoTrangThai{get;set;}=new(); public List<(string Ten,decimal DoanhThu)> Top{get;set;}=new(); }

public class AvailabilityVM { public DateTime TuNgay{get;set;} public DateTime DenNgay{get;set;} public string? Q{get;set;} public List<HopDong> HopDong{get;set;}=new(); public List<ThietBi> ThietBi{get;set;}=new(); public HashSet<string> MaThietBiBan{get;set;}=new();
 // Số máy còn trống theo "chi nhánh|dòng máy" do Backend tính (đã trừ giữ chỗ, hợp đồng chưa phân bổ máy và thời gian đệm). null = chưa lấy được.
 public Dictionary<string,int?> ConTrong{get;set;}=new();
 public int BufferPhut{get;set;}
 public string? CanhBao{get;set;}
}


public class DanhGiaHangVM { public string Ma{get;set;}=""; public string KhachHang{get;set;}=""; public string MaHopDong{get;set;}=""; public string? MaThietBi{get;set;} public byte SoSao{get;set;} public string? NhanXet{get;set;} public DateTime Ngay{get;set;} public string? TrangThai{get;set;} public string? GhiChu{get;set;} }
public class DanhMucVM { public List<DanhMuc> DanhMuc{get;set;}=new(); public List<ThuongHieu> ThuongHieu{get;set;}=new(); public List<DongMay> DongMay{get;set;}=new(); public Dictionary<string,int> SoThietBi{get;set;}=new(); public List<DanhGiaHangVM> DanhGia{get;set;}=new(); public Dictionary<string,RentalCamera.Services.GiamGiaHienThi> GiamGia{get;set;}=new(); public bool HoTroGiamTheoThoiGian{get;set;} }
public class DongMayFormVM { public string Prefix{get;set;}=""; public DongMay? Dong{get;set;} public List<DanhMuc> DanhMuc{get;set;}=new(); public List<ThuongHieu> ThuongHieu{get;set;}=new(); public RentalCamera.Services.GiamGiaHienThi? Giam{get;set;} public bool HoTroGiamTheoThoiGian{get;set;} }

// Một dòng trong "Lịch sử bảo trì / hư hỏng" ở trang chi tiết thiết bị.
// DB Schema33 không có bảng nhật ký bảo trì riêng, nên lịch sử được ghép từ:
// kết quả kiểm tra khi nhận trả (ChiTietHopDong), phiếu phạt hư hỏng/thiếu phụ kiện (PhieuPhat) và ảnh hư hỏng (AnhBienBan).
public class LichSuBaoTriVM {
 public DateTime? ThoiGian {get;set;}
 public string Loai {get;set;}=""; // KIEM_TRA | PHIEU_PHAT
 public string TieuDe {get;set;}="";
 public string? MoTa {get;set;}
 public string? MaHopDong {get;set;}
 public decimal? SoTien {get;set;}
 public string? TrangThai {get;set;}
 public List<string> Anh {get;set;}=new();
}
