using System;
using System.Collections.Generic;
using System.IO;
#if NETFRAMEWORK
using System.Net.Cache;
#endif
using System.Net.Http;
using System.Net.Http.Headers;
using System.Threading.Tasks;

namespace AddonUpdater.Core
{
    /// <summary>
    /// Downloads from the public "latest" release by direct link: no GitHub API and
    /// no token. The tag is named in the URL, so it does not depend on which release
    /// GitHub marks as the latest one.
    /// </summary>
    public sealed class ReleaseClient : IDisposable
    {
        public const string Repository = "https://github.com/danielperezmartinez/wow-addons";
        public const string AddonsBase = Repository + "/releases/download/latest/";
        public const string AppRelease = Repository + "/releases/tag/instalador";

        private readonly HttpClient _http;

        public ReleaseClient(string appVersion)
        {
            // Never reuse a cached copy: the release is replaced in place, and the asset
            // server sends no caching rules, so .NET Framework could keep handing back
            // the previous versions.json until the app was restarted.
#if NETFRAMEWORK
            var handler = new WebRequestHandler
            {
                CachePolicy = new RequestCachePolicy(RequestCacheLevel.NoCacheNoStore),
            };
#else
            var handler = new HttpClientHandler(); // no HTTP cache in modern .NET (tests)
#endif
            _http = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(60) };
            _http.DefaultRequestHeaders.UserAgent.ParseAdd("wow-addons-AddonUpdater/" + appVersion);
            _http.DefaultRequestHeaders.CacheControl = new CacheControlHeaderValue { NoCache = true, NoStore = true };
            _http.DefaultRequestHeaders.Pragma.Add(new NameValueHeaderValue("no-cache"));
        }

        /// <summary>Addon name → version, from versions.json.</summary>
        public async Task<Dictionary<string, string>> GetVersionsAsync()
        {
            using (HttpResponseMessage response = await _http.GetAsync(AddonsBase + "versions.json").ConfigureAwait(false))
            {
                EnsureSuccess(response, "versions.json");
                string json = await response.Content.ReadAsStringAsync().ConfigureAwait(false);
                return FlatJson.Parse(json);
            }
        }

        public async Task DownloadAddonAsync(string addonName, string destination)
        {
            using (HttpResponseMessage response = await _http.GetAsync(AddonsBase + Uri.EscapeDataString(addonName) + ".zip", HttpCompletionOption.ResponseHeadersRead).ConfigureAwait(false))
            {
                EnsureSuccess(response, addonName + ".zip");
                Directory.CreateDirectory(Path.GetDirectoryName(destination));
                using (Stream input = await response.Content.ReadAsStreamAsync().ConfigureAwait(false))
                using (var output = new FileStream(destination, FileMode.Create, FileAccess.Write))
                {
                    await input.CopyToAsync(output).ConfigureAwait(false);
                }
            }
        }

        public void Dispose() => _http.Dispose();

        private static void EnsureSuccess(HttpResponseMessage response, string what)
        {
            if (response.IsSuccessStatusCode) return;
            int code = (int)response.StatusCode;
            string hint = code == 404 ? " (¿se está publicando la release en este momento? prueba en un minuto)" : "";
            throw new HttpRequestException($"No se pudo descargar {what}: HTTP {code}{hint}");
        }
    }
}
