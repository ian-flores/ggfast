// On the site, play the films in place. The README (and any page without
// JavaScript) shows the poster image linked to the video file instead.
var filmRoot = new URL(".", document.currentScript.src).href;
document.addEventListener("DOMContentLoaded", function () {
  document.querySelectorAll('a[href$="-film.mp4"]').forEach(function (link) {
    var poster = link.querySelector("img");
    if (!poster) return;
    // The films sit next to this script, whatever page we are on.
    var film = filmRoot + link.href.split("/").pop().replace(/\.mp4$/, "");
    var video = document.createElement("video");
    video.className = "explainer";
    video.controls = true;
    video.preload = "none";
    video.playsInline = true;
    video.poster = film + ".jpg";
    video.src = film + ".mp4";
    video.setAttribute("aria-label", poster.alt);
    var track = document.createElement("track");
    track.kind = "captions";
    track.srclang = "en";
    track.label = "English";
    track.src = film + ".vtt";
    video.appendChild(track);
    link.replaceWith(video);
  });
});
