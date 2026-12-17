using System.Linq;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace CafeMarahuyo.Api.Filters
{
    /// <summary>
    /// Turns SQL Server errors into a JSON message the screen can show: { "error": "..." }.
    ///   THROW 50400 in a stored procedure         -> 400 Bad Request
    ///   THROW 50404                               -> 404 Not Found
    ///   THROW 50409                               -> 409 Conflict
    ///   UNIQUE rule            (error 2627, 2601) -> 409 Conflict
    ///   FOREIGN KEY rule       (error 547)        -> 409 Conflict
    ///   CHECK rule             (error 547)        -> 400 Bad Request
    ///   NULL in a NOT NULL column (error 515)     -> 400 Bad Request
    ///   Text too long          (error 2628, 8152) -> 400 Bad Request
    /// Any other database error stays a 500 error.
    /// </summary>
    public class SqlServerExceptionFilter : IExceptionFilter
    {
        public void OnException(ExceptionContext context)
        {
            var ex = context.Exception as SqlException
                     ?? (context.Exception as DbUpdateException)?.InnerException as SqlException;
            if (ex == null) return;

            // A THROW from our procedures (50000+) wins over follow-up errors in the same batch.
            var error = ex.Errors.Cast<SqlError>().FirstOrDefault(e => e.Number >= 50000) ?? ex.Errors[0];

            IActionResult? result = error.Number switch
            {
                50400 => new BadRequestObjectResult(new { error = error.Message }),
                50404 => new NotFoundObjectResult(new { error = error.Message }),
                50409 => new ConflictObjectResult(new { error = error.Message }),
                2627 or 2601 => new ConflictObjectResult(new { error = $"This value already exists (rule {RuleName(error.Message)})." }),
                547 when error.Message.Contains("CHECK constraint")
                     => new BadRequestObjectResult(new { error = $"Value not allowed (rule {RuleName(error.Message)})." }),
                547  => new ConflictObjectResult(new { error = $"This record is linked to other records (rule {RuleName(error.Message)})." }),
                515  => new BadRequestObjectResult(new { error = $"{ColumnName(error.Message)} is required." }),
                2628 or 8152 => new BadRequestObjectResult(new { error = "A value is too long." }),
                _ => null
            };

            if (result != null)
            {
                context.Result = result;
                context.ExceptionHandled = true;
            }
        }

        // SQL Server puts the rule name in quotes, e.g.  ... the CHECK constraint "ck_users_role" ...
        private static string RuleName(string message) =>
            Regex.Match(message, "(?:constraint|index) [\"']([^\"']+)[\"']").Groups[1].Value;

        // e.g.  Cannot insert the value NULL into column 'name', table ...
        private static string ColumnName(string message) =>
            Regex.Match(message, "column '([^']+)'").Groups[1].Value;
    }
}
