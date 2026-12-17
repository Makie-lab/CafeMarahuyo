using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace CafeMarahuyo.Api.Filters
{
    /// <summary>
    /// Turns database errors into a JSON message the screen can show: { "error": "..." }.
    ///   RAISE EXCEPTION in a stored procedure   (P0001) -> 400 Bad Request
    ///   ... USING ERRCODE = 'no_data_found'      (P0002) -> 404 Not Found
    ///   UNIQUE rule / duplicate check            (23505) -> 409 Conflict
    ///   FOREIGN KEY rule                         (23503) -> 409 Conflict
    ///   CHECK rule                               (23514) -> 400 Bad Request
    /// Any other database error stays a 500 error.
    /// </summary>
    public class PostgresExceptionFilter : IExceptionFilter
    {
        public void OnException(ExceptionContext context)
        {
            var pg = context.Exception as PostgresException
                     ?? (context.Exception as DbUpdateException)?.InnerException as PostgresException;
            if (pg == null) return;

            IActionResult? result = pg.SqlState switch
            {
                PostgresErrorCodes.RaiseException      => new BadRequestObjectResult(new { error = pg.MessageText }),
                PostgresErrorCodes.NoDataFound         => new NotFoundObjectResult(new { error = pg.MessageText }),
                PostgresErrorCodes.UniqueViolation     => new ConflictObjectResult(new { error = pg.MessageText }),
                PostgresErrorCodes.ForeignKeyViolation => new ConflictObjectResult(new { error = $"This record is linked to other records (rule {pg.ConstraintName})." }),
                PostgresErrorCodes.CheckViolation      => new BadRequestObjectResult(new { error = $"Value not allowed (rule {pg.ConstraintName})." }),
                PostgresErrorCodes.NotNullViolation    => new BadRequestObjectResult(new { error = $"{pg.ColumnName} is required." }),
                _ => null
            };

            if (result != null)
            {
                context.Result = result;
                context.ExceptionHandled = true;
            }
        }
    }
}
