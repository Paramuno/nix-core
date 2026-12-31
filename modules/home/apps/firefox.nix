{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.myModules.apps.firefox = {
    enable = lib.mkEnableOption "firefox";
    scale = lib.mkOption {
      type = lib.types.str;
      default = "1.5";
      description = "layout.css.devPixelsPerPx (Firefox-only scaling).";
    };
  };
  config = lib.mkIf config.myModules.apps.firefox.enable {
    programs.firefox = {
      enable = true;
      # No pref for keybindings: autoconfig JS. Open File moves to Ctrl+Shift+O, unbinding Library.
      # Alt+H/L switch tabs as in nvim, also while a page loads (Vimium can't).
      # jk = Esc in text fields, as in nvim (Vimium can't map plain keys there); not in password fields.
      package = pkgs.firefox.override {
        extraPrefsFiles = [
          (pkgs.writeText "firefox-keys.js" ''
            try {
              Services.obs.addObserver((win) => {
                const doc = win.document;
                const key = doc.getElementById("openFileKb");
                if (!key) return;
                doc.getElementById("manBookmarkKb")?.remove();
                key.setAttribute("modifiers", "accel,shift");
                for (const [k, command] of [["H", "Browser:PrevTab"], ["L", "Browser:NextTab"]]) {
                  const tabKey = doc.createXULElement("key");
                  tabKey.setAttribute("modifiers", "alt");
                  tabKey.setAttribute("key", k);
                  tabKey.setAttribute("command", command);
                  key.parentNode.append(tabKey);
                }
                const set = key.parentNode; // re-insert: rebuilds the keyset's cached handlers
                set.parentNode.insertBefore(set, set.nextSibling);

                const utils = win.windowUtils;
                const tip = Cc["@mozilla.org/text-input-processor;1"].createInstance(Ci.nsITextInputProcessor);
                let lastJ = -Infinity;
                win.addEventListener("keydown", (e) => {
                  const typing = utils.IMEStatus === utils.IME_STATUS_ENABLED &&
                    !(e.ctrlKey || e.altKey || e.metaKey || e.shiftKey || e.repeat || e.isComposing);
                  if (typing && e.key === "k" && e.timeStamp - lastJ < 300) {
                    e.preventDefault();
                    e.stopImmediatePropagation();
                    win.setTimeout(() => { // no synthetic keys while a real one is being handled
                      if (!tip.beginInputTransaction(win, () => true)) return;
                      for (const [name, keyCode] of [["Backspace", 8], ["Escape", 27]]) { // drop the j, then Esc
                        const press = new win.KeyboardEvent("", { key: name, code: name, keyCode });
                        tip.keydown(press);
                        tip.keyup(press);
                      }
                    }, 0);
                  }
                  lastJ = typing && e.key === "j" ? e.timeStamp : -Infinity;
                }, true);
              }, "browser-delayed-startup-finished");
            } catch (e) {
              Cu.reportError(e);
            }
          '')
        ];
      };
      # configPath = "${config.xdg.configHome}/mozilla/firefox";
      configPath = ".mozilla/firefox";
      profiles.default = {
        id = 0;
        name = "default";
        isDefault = true;
        settings = {
          "extensions.autoDisableScopes" = 0;
          "browser.startup.page" = 3; # open previous windows and tabs (lab: student-env wipes sessions)
          "browser.startup.homepage" = "about:home"; # Firefox Home for new windows and tabs
          "browser.tabs.warnOnClose" = false;
          "widget.use-xdg-desktop-portal.file-picker" = 1; # yazi portal picker
          "toolkit.legacyUserProfileCustomizations.stylesheets" = true; # enable custom stylesheets
          "browser.tabs.inTitlebar" = 1; # firefox must use it's own titlebar to be targeteable by css
          "browser.tabs.drawInTitlebar" = true;
          "signon.rememberSignons" = false; # no password remember prompt
          "ui.key.menuAccessKeyFocuses" = false; # remove alt menu focus
          "ui.key.menuAccessKey" = 0; # no Alt+letter menus (Alt+H = Help); F10 still opens them
          "browser.download.folderList" = 2; # 0 desktop | 1 system downloads | 2 custom location
          "browser.download.dir" = "${config.home.homeDirectory}/Downloads";
          "browser.download.alwaysOpenPanel" = false; # no popup when a download starts...
          "browser.download.panel.shown" = true; # ...not even a profile's first
          "widget.wayland.fractional-scale.enabled" = true;
          "layout.css.devPixelsPerPx" = config.myModules.apps.firefox.scale;
          "browser.quitShortcut.disabled" = true; # no <C-q> to quit
          "browser.urlbar.autoFill.adaptiveHistory.enabled" = true; # autofill URL
          "extensions.update.enabled" = false; # nix pins addon versions
          "extensions.webextensions.keepStorageOnUninstall" = true;
          "extensions.webextensions.keepUuidOnUninstall" = true;
          "browser.newtabpage.activity-stream.logowordmark.alwaysVisible" = false; # no Firefox logo
          "browser.newtabpage.activity-stream.topSitesRows" = 2;
        };
        bookmarks = {
          force = true;
          settings = [
            {
              name = "Telegram Web";
              keyword = "te";
              url = "https://web.telegram.org";
            }
            {
              name = "Tailscale Machines";
              keyword = "ma";
              url = "https://console.tailscale.com/admin/machines";
            }
            {
              name = "Webmail KHM";
              keyword = "we";
              url = "https://webmail.khm.de";
            }
            {
              name = "Claude code";
              keyword = "co";
              url = "https://claude.ai/code/";
            }
          ];
        };
        search = {
          force = true;
          default = "google";
          engines = {
            bing.metaData.hidden = true;
            perplexity.metaData.hidden = true;
            "Gemini" = {
              urls = [
                {
                  template = "https://gemini.google.com/app?q={searchTerms}";
                }
              ];
              icon = "https://gstatic.com/images/branding/product/1x/gemini_48dp.png";
              updateInterval = 24 * 60 * 60 * 1000;
              definedAliases = [ "@g" ];
            };
            "Nix Packages" = {
              # another search engine example
              urls = [
                {
                  template = "https://search.nixos.org/packages";
                  params = [
                    {
                      name = "type";
                      value = "packages";
                    }
                    {
                      name = "query";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];
              icon = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
              definedAliases = [ "@np" ];
            };
          };
        };
        userChrome = ''
          /* Hide the Minimize, Maximize, and Close buttons */
          .titlebar-buttonbox-container {
            display: none !important;
          }
          /* Optional: Also hide the space they leave behind in the nav-bar */
          #nav-bar .titlebar-buttonbox-container {
            display: none !important;
          }
          /* Optional: If using tabs in titlebar, remove the extra padding on the right */
          .titlebar-spacer[type="post-tabs"] {
            display: none !important;
          }
        '';
        extensions.packages =
          with pkgs.nur.repos.rycee.firefox-addons;
          [
            vimium-c
            darkreader
            violentmonkey
            bitwarden
            # onetab
            reddit-enhancement-suite
            copy-as-markdown
            ublock-origin
            videospeed
          ]
          ++ [
            (buildFirefoxXpiAddon {
              pname = "nonstop-vimium";
              version = "0.0.7"; # Verify current version
              addonId = "nonstop-vimium-c@example.com";
              url = "https://addons.mozilla.org/firefox/downloads/file/4744068/nonstop_vimium-0.0.7.xpi";
              sha256 = "0kid50hg2919m75647nrviqfka0kds9wcx9dpdjdxz502pqsr222";
              meta = with pkgs.lib; {
                description = "Makes Vimium C work in the PDF view on Firefox.";
                license = licenses.unfree;
                platforms = platforms.all;
              };
            })
            (
              if lib.versionAtLeast (lib.getVersion onetab) "2.20" then
                onetab
              else
                buildFirefoxXpiAddon {
                  pname = "onetab";
                  version = "2.20";
                  addonId = "extension@one-tab.com";
                  url = "https://addons.mozilla.org/firefox/downloads/file/5042610/onetab-2.20.xpi";
                  sha256 = "f4cbd1015e1c265f31dc7d8e74252b7ac57dafe93bd3df32d8e64d59230f4174";
                  meta.license = pkgs.lib.licenses.unfree;
                }
            )
          ];
      };
    };
  };
}
