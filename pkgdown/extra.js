// On the site, play the film in place. The README (and any page without
// JavaScript) shows the poster image linked to the video file instead.
document.addEventListener("DOMContentLoaded", function () {
  var link = document.querySelector('a[href$="ggfast-film.mp4"]');
  var poster = link && link.querySelector("img");
  if (!poster) return;
  var video = document.createElement("video");
  video.className = "explainer";
  video.controls = true;
  video.preload = "none";
  video.playsInline = true;
  video.poster = "ggfast-film.jpg";
  video.src = "ggfast-film.mp4";
  video.setAttribute("aria-label", poster.alt);
  var track = document.createElement("track");
  track.kind = "captions";
  track.srclang = "en";
  track.label = "English";
  track.src = "ggfast-film.vtt";
  video.appendChild(track);
  link.replaceWith(video);
});
