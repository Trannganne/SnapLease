using System.Net.Http.Json;
using Microsoft.AspNetCore.Mvc;
namespace RentalCamera.Controllers;
public class AuthController:Controller {
 private readonly IHttpClientFactory _clients; public AuthController(IHttpClientFactory clients)=>_clients=clients;
 [HttpGet] public IActionResult Login(){ViewBag.Error=TempData["Error"];ViewBag.Ok=TempData["Ok"];return View();}
 [HttpPost] [ValidateAntiForgeryToken] public async Task<IActionResult> Login(string username,string password,bool remember=false){
  if(string.IsNullOrWhiteSpace(username)||string.IsNullOrWhiteSpace(password)){ViewBag.Error="Vui lòng nhập đầy đủ tên đăng nhập và mật khẩu.";return View();}
  try{
   var client=_clients.CreateClient("RentalCameraApi");
   var res=await client.PostAsJsonAsync("api/auth/login",new{tenDangNhap=username.Trim(),matKhau=password});
   if(!res.IsSuccessStatusCode){ViewBag.Error=res.StatusCode switch{System.Net.HttpStatusCode.Unauthorized=>"Tên đăng nhập hoặc mật khẩu không đúng.",System.Net.HttpStatusCode.TooManyRequests=>"Có quá nhiều lượt đăng nhập trong thời gian ngắn. Vui lòng thử lại sau khoảng 1 phút.",_=>"Đăng nhập thất bại. Vui lòng kiểm tra thông tin."};return View();}
   var data=await res.Content.ReadFromJsonAsync<LoginResponse>(); if(data is null||string.IsNullOrWhiteSpace(data.AccessToken)){ViewBag.Error="Đăng nhập chưa thành công. Vui lòng thử lại sau.";return View();}
   var role = data.VaiTro?.Trim().ToUpperInvariant(); if (role is not ("ADMIN" or "NHAN_VIEN")) { HttpContext.Session.Clear(); ViewBag.Error="Tài khoản không có quyền truy cập trang quản trị."; return View(); } HttpContext.Session.Clear(); HttpContext.Session.SetString("User",data.TenDangNhap??username); HttpContext.Session.SetString("Role",data.VaiTro??""); HttpContext.Session.SetString("AccountId",data.MaTaiKhoan??""); HttpContext.Session.SetString("AccessToken",data.AccessToken); if(data.ExpiresInSeconds>0) HttpContext.Session.SetString("TokenExpiresAt",DateTimeOffset.UtcNow.AddSeconds(data.ExpiresInSeconds).ToUnixTimeSeconds().ToString());
   return RedirectToAction("Index","Home");
  }catch(HttpRequestException){ViewBag.Error="Không kết nối được hệ thống. Vui lòng thử lại sau hoặc liên hệ quản trị viên.";return View();}
 }
 public IActionResult Logout(){HttpContext.Session.Clear();return RedirectToAction("Login");}
 private sealed class LoginResponse{public string AccessToken{get;set;}="";public string? TokenType{get;set;}public int ExpiresInSeconds{get;set;}public string? MaTaiKhoan{get;set;}public string? TenDangNhap{get;set;}public string? VaiTro{get;set;}}
}
