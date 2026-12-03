// Progressive enhancement for the guide: example tabs, copy buttons, the
// glossary filter and the small-screen menu. The pages read correctly without any of it.
(function () {
  "use strict";
  var script = document.currentScript;
  var STORAGE_KEY = "guide-tab";

  function stored() {
    try { return window.localStorage.getItem(STORAGE_KEY); } catch (error) { return null; }
  }

  function remember(kind) {
    try { window.localStorage.setItem(STORAGE_KEY, kind); } catch (error) { /* private browsing */ }
  }

  // Choosing a language in one example switches every example on the page,
  // because a reader who wants Ruby wants it everywhere.
  function select(kind) {
    document.querySelectorAll(".example.tabbed").forEach(function (example) {
      var panels = example.querySelectorAll(".tab-panel");
      var available = Array.prototype.some.call(panels, function (panel) { return panel.dataset.tab === kind; });
      var chosen = available ? kind : panels[0].dataset.tab;
      panels.forEach(function (panel) { panel.hidden = panel.dataset.tab !== chosen; });
      example.querySelectorAll(".tabs button").forEach(function (button) {
        button.setAttribute("aria-selected", String(button.dataset.tab === chosen));
      });
    });
  }

  document.querySelectorAll(".example").forEach(function (example) {
    var panels = example.querySelectorAll(".tab-panel");
    if (panels.length < 2) { return; }

    var tabs = document.createElement("div");
    tabs.className = "tabs";
    tabs.setAttribute("role", "tablist");
    panels.forEach(function (panel) {
      var button = document.createElement("button");
      button.type = "button";
      button.setAttribute("role", "tab");
      button.dataset.tab = panel.dataset.tab;
      button.textContent = panel.querySelector(".tab-label").textContent;
      button.addEventListener("click", function () {
        var before = button.getBoundingClientRect().top;
        remember(button.dataset.tab);
        select(button.dataset.tab);
        // Other examples above may have changed height; keep this one still.
        window.scrollBy(0, button.getBoundingClientRect().top - before);
      });
      tabs.appendChild(button);
      panel.setAttribute("role", "tabpanel");
    });
    example.insertBefore(tabs, example.firstChild);
    example.classList.add("tabbed");
  });
  select(stored() || "");

  if (navigator.clipboard) {
    document.querySelectorAll("div.highlight").forEach(function (block) {
      var button = document.createElement("button");
      button.type = "button";
      button.className = "copy";
      button.textContent = script.dataset.copy;
      button.addEventListener("click", function () {
        navigator.clipboard.writeText(block.querySelector("code").textContent).then(function () {
          button.textContent = script.dataset.copied;
          window.setTimeout(function () { button.textContent = script.dataset.copy; }, 1500);
        });
      });
      block.appendChild(button);
    });
  }

  // The glossary is a lookup table, so let the reader type what they are
  // looking for in any of its three languages.
  document.querySelectorAll(".glossary").forEach(function (glossary) {
    var input = document.createElement("input");
    input.type = "search";
    input.className = "glossary-filter";
    input.placeholder = glossary.dataset.filter;
    input.setAttribute("aria-label", glossary.dataset.filter);
    var empty = document.createElement("p");
    empty.className = "glossary-empty";
    empty.textContent = glossary.dataset.empty;
    empty.hidden = true;
    glossary.insertBefore(input, glossary.firstChild);
    glossary.appendChild(empty);

    input.addEventListener("input", function () {
      var needle = input.value.trim().toLowerCase();
      var shown = 0;
      glossary.querySelectorAll("section").forEach(function (section) {
        var visible = 0;
        section.querySelectorAll("tbody tr").forEach(function (row) {
          var match = row.textContent.toLowerCase().indexOf(needle) !== -1;
          row.hidden = !match;
          if (match) { visible += 1; }
        });
        section.hidden = visible === 0;
        shown += visible;
      });
      empty.hidden = shown > 0;
    });
  });

  var menu = document.querySelector(".menu-button");
  if (menu) {
    menu.addEventListener("click", function () {
      var open = document.documentElement.classList.toggle("menu-open");
      menu.setAttribute("aria-expanded", String(open));
    });
  }
})();
