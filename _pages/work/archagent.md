---
published: false
layout: case-study
project: archagent
title: "Case study: ArchAgent, from a prompt or sketch to a 3D house"
description: "How I built ArchAgent, a multi-agent LLM platform that turns a written brief or a sketch into a house-scale 3D model, built in Blender and shown in an in-browser viewer."
lang: en
locale: en_US
ref: case-study-archagent
permalink: /work/archagent/
---

## The problem

Getting from a description of a house, or a rough sketch of one, to a 3D model you can walk around is manual modelling work. A general-purpose chat model can describe a house, and can even write modelling code, but on its own it does not check whether the walls can carry the roof or whether the layout follows building rules, and its output is text, not a model you can open and edit.

I wanted a system where you describe the house you have in mind, in words or with a sketch, and get back a 3D architectural shell that has been reasoned about the way a small design team would reason about it.

## What I built

ArchAgent is a multi-agent platform that runs that whole path: **prompt or sketch → a team of LLM agents → a typed house specification → a model built in Blender → an in-browser 3D viewer and editor.**

- **A team of specialist agents.** Five agents work together on every chat turn, each with one job: an Architect, a Structural Engineer, a Code Compliance agent, a Blender Coder and a Construction Documenter. I orchestrate them with LangGraph, so each one's responsibility and hand-off is explicit rather than buried in a single long prompt.
- **A typed specification in the middle.** The agents do not hand each other free text. They agree on a typed house specification, and only that specification goes on to be built. This is what keeps the structural and code-compliance reasoning attached to the model that actually gets made.
- **A real 3D build.** A separate worker service keeps Blender running behind an API and builds the model from the specification, so the result is real geometry, not an illustration.
- **A viewer in the browser.** The web service serves a React Three Fiber viewer and editor, so you see and adjust the result in the browser without installing anything. Designs are kept in a gallery.
- **Beyond the screen.** The platform can export print-ready files for fabrication, and can take a photo as a starting point for a 3D scene. Connecting to 3D printers is opt-in, documented with its own threat statement and the requests it refuses.

The whole platform runs as two Docker services: a web service that combines FastAPI, FastMCP, the LangGraph agents, the gallery and the viewer, and the Blender worker.

## My role

I am the author of ArchAgent. I designed the agent pipeline and the specification the agents share, built the Blender worker, the API and the browser viewer, and I package and release it.

## The outcome

ArchAgent works end to end: a prompt or a sketch goes in, and a house-scale 3D model comes out that you can view and edit in the browser and export for fabrication. It ships as tagged releases that anyone can self-host on a Linux server with Docker Compose, with a deployment guide that covers the reverse proxy, backups, upgrades and troubleshooting, a changelog and a published roadmap. It is still in active development.

The code is private. If you would like to see it working, I am happy to give you a demo or walk you through how it is built.

## What this means for your project

This is the kind of LLM work I do for Clients: not a chat box on top of a model, but agents with clear responsibilities that use real tools, agree on structured output your software can rely on, and end in something your users can see and use. And it is built to be deployed and run, not only demonstrated.
