using System.IO;
using System.Reflection;

namespace CafeMarahuyo.Shared.Data
{
    /// <summary>
    /// Reads the .sql files in the Database folder. They are embedded in the CafeMarahuyo.Shared assembly
    /// and executed by the migration "AddConstraintsViewsAndProcedures".
    /// </summary>
    public static class SqlScripts
    {
        public static string Load(string fileName)
        {
            var assembly = typeof(SqlScripts).Assembly;
            var resourceName = $"CafeMarahuyo.Shared.Database.{fileName}";
            using var stream = assembly.GetManifestResourceStream(resourceName)
                ?? throw new FileNotFoundException($"Embedded SQL script not found: {resourceName}");
            using var reader = new StreamReader(stream);
            return reader.ReadToEnd();
        }
    }
}
