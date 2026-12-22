(function () {
  var tabs = Array.prototype.slice.call(document.querySelectorAll('[role="tab"]'));
  tabs.forEach(function (tab) {
    tab.addEventListener("click", function () {
      tabs.forEach(function (other) {
        var selected = other === tab;
        other.setAttribute("aria-selected", selected ? "true" : "false");
        var panelId = other.getAttribute("aria-controls");
        var panel = panelId ? document.getElementById(panelId) : null;
        if (panel) {
          panel.hidden = !selected;
        }
      });
    });
  });

  function formatBytes(bytes) {
    if (!bytes || bytes <= 0) return "";
    var mb = bytes / (1024 * 1024);
    return mb.toFixed(1) + " MB";
  }

  var apiUrl = "https://api.github.com/repos/lukegskw/Ephyrio/releases/latest";
  fetch(apiUrl, { headers: { Accept: "application/vnd.github+json" } })
    .then(function (response) {
      if (!response.ok) return null;
      return response.json();
    })
    .then(function (release) {
      if (!release || !Array.isArray(release.assets)) return;
      var dmg = release.assets.find(function (asset) {
        return typeof asset.name === "string" && asset.name.endsWith(".dmg");
      });
      var sha = release.assets.find(function (asset) {
        return typeof asset.name === "string" && asset.name.endsWith(".dmg.sha256");
      });
      var version = release.tag_name || "";

      var specVersion = document.getElementById("spec-version");
      if (specVersion && version) {
        specVersion.textContent = version;
      }

      if (dmg && dmg.browser_download_url) {
        var sizeLabel = formatBytes(dmg.size);
        var label = "Download for macOS (" + version + (sizeLabel ? ", " + sizeLabel : "") + ")";

        var heroBtn = document.getElementById("hero-dmg-btn");
        if (heroBtn) {
          heroBtn.href = dmg.browser_download_url;
          heroBtn.textContent = label;
        }

        var sectionBtn = document.getElementById("section-dmg-btn");
        if (sectionBtn) {
          sectionBtn.href = dmg.browser_download_url;
          sectionBtn.textContent = "Download " + dmg.name;
        }

        var releaseMeta = document.getElementById("release-meta");
        if (releaseMeta) {
          releaseMeta.textContent =
            version +
            (sizeLabel ? " · " + sizeLabel : "") +
            " · Universal (Apple Silicon & Intel) · macOS 15+ · Signed & notarized by Apple";
        }
      }

      if (sha && sha.browser_download_url) {
        var checksumLink = document.getElementById("checksum-link");
        if (checksumLink) {
          checksumLink.href = sha.browser_download_url;
          checksumLink.textContent = "Download SHA-256";
        }
        var checksumCmd = document.getElementById("checksum-cmd");
        if (checksumCmd) {
          checksumCmd.textContent = "shasum -a 256 -c " + sha.name;
        }
      }
    })
    .catch(function () {
      // Leave static fallback links pointing to GitHub Releases.
    });
})();
