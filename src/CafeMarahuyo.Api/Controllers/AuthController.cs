using System.Threading.Tasks;
using CafeMarahuyo.Shared.Auth;
using CafeMarahuyo.Shared.Data;
using CafeMarahuyo.Shared.DTOs;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using System.Security.Claims;
using System.Linq;

namespace CafeMarahuyo.Api.Controllers
{
    [ApiController]
    [Route("api/auth")]
    public class AuthController : ControllerBase
    {
        private readonly CafeDbContext _context;
        private readonly Microsoft.Extensions.Configuration.IConfiguration _config;

        public AuthController(CafeDbContext context, Microsoft.Extensions.Configuration.IConfiguration config)
        {
            _context = context;
            _config = config;
        }

        [HttpPost("login")]
        public async Task<IActionResult> Login([FromBody] LoginRequest req)
        {
            if (string.IsNullOrEmpty(req.Username) || string.IsNullOrEmpty(req.Password))
                return BadRequest(new { error = "Username and password are required" });

            // The password hash is needed to check the password, so login reads the users table directly.
            var user = await _context.Users.FirstOrDefaultAsync(u => u.Username == req.Username);
            if (user == null)
                return Unauthorized(new { error = "Invalid credentials" });

            bool validPassword = BCrypt.Net.BCrypt.Verify(req.Password, user.PasswordHash);
            if (!validPassword)
                return Unauthorized(new { error = "Invalid credentials" });

            var token = JwtHelper.GenerateToken(user.Id, user.Username, user.Role, user.DisplayName);

            return Ok(new LoginResponse
            {
                Token = token,
                User = new UserDto
                {
                    Id = user.Id,
                    Username = user.Username,
                    DisplayName = user.DisplayName,
                    Role = user.Role
                }
            });
        }

        [HttpGet("me")]
        [Authorize]
        public IActionResult GetMe()
        {
            var userIdStr = User.FindFirstValue("id");
            var username = User.FindFirstValue("username");
            var displayName = User.FindFirstValue("displayName");
            var role = User.FindFirstValue(ClaimTypes.Role) ?? User.FindFirstValue("role");

            return Ok(new
            {
                id = int.Parse(userIdStr!),
                username,
                displayName,
                role
            });
        }

        // VIEW: vw_users (no password hash)
        [HttpGet("users")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> GetUsers()
        {
            var users = await _context.VwUsers
                .OrderByDescending(u => u.CreatedAt)
                .Select(u => new UserDto
                {
                    Id = u.Id,
                    Username = u.Username,
                    DisplayName = u.DisplayName,
                    Role = u.Role,
                    CreatedAt = u.CreatedAt
                })
                .ToListAsync();

            return Ok(users);
        }

        // SP: usp_delete_user (not found / cannot delete yourself / user has inventory logs)
        [HttpDelete("users/{id}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> DeleteUser(int id)
        {
            var currentUserId = int.Parse(User.FindFirstValue("id")!);
            await _context.CallAsync("usp_delete_user", id, currentUserId);
            return Ok(new { message = "User deleted successfully" });
        }

        // SP: usp_register_user
        [HttpPost("register")]
        public async Task<IActionResult> Register([FromBody] RegisterRequest req)
        {
            if (string.IsNullOrEmpty(req.Username) || string.IsNullOrEmpty(req.Password) || string.IsNullOrEmpty(req.DisplayName))
                return BadRequest(new { error = "Username, password, and display name are required" });

            var validRoles = new[] { "admin", "staff", "Inventory Manager" };
            if (!string.IsNullOrEmpty(req.Role) && !validRoles.Contains(req.Role))
                return BadRequest(new { error = "Role must be admin, staff, or Inventory Manager" });

            var role = req.Role ?? "staff";

            if (role == "admin")
            {
                var secretKey = _config["AdminSecretKey"];
                if (string.IsNullOrEmpty(req.SecretKey) || req.SecretKey != secretKey)
                {
                    return Unauthorized(new { error = "Admin secret key is required to register an admin account." });
                }
            }

            // The password is hashed here, so the database only stores the BCrypt hash.
            var passwordHash = BCrypt.Net.BCrypt.HashPassword(req.Password);
            var result = await _context.CallAsync("usp_register_user", req.Username, passwordHash, req.DisplayName, role);

            return StatusCode(201, new
            {
                id = (int)result["p_user_id"]!,
                username = req.Username,
                displayName = req.DisplayName,
                role
            });
        }
    }
}
