---
layout: case-study
project: multicam-edge-ai
title: "Case study: multi-camera detection, tracking and counting at the edge"
description: "How I built a multi-camera edge AI platform that detects, tracks, counts and estimates pose on several RTSP streams with YOLOv8 and ByteTrack, runs on NVIDIA Jetson with TensorRT and DeepStream, and reports per-camera metrics to Prometheus and Grafana."
lang: en
locale: en_US
ref: case-study-multicam-edge-ai
permalink: /work/multicam-edge-ai/
---

## The problem

A single camera with an object detector is a weekend project. A site with several cameras is a different problem. Each stream drops and reconnects on its own schedule, each camera needs its own counting lines and zones, and loading one copy of the model per camera wastes the memory a small edge device does not have. Usually this ends up as one script per camera, copied and edited, with no shared view of what any of them is doing.

I wanted one platform that runs all the cameras on a site from a single configuration, on hardware that sits next to the cameras, and that tells you how each camera is doing.

## What I built

**One runtime for many cameras.** Each camera is declared in one YAML file, with per-camera settings merged over shared defaults. A camera manager runs each camera as its own instance, with its own stream thread, tracker and counter, so one camera's state never leaks into another's. Streams are read over RTSP in threads that reconnect automatically when a camera drops. The detectors live in a shared pool keyed by model, so cameras that use the same model share one copy of it, and a micro-batching wrapper groups frames before they reach the detector.

**Detection, tracking, counting and pose.** Detection uses YOLOv8, any size from nano to extra-large, with configurable confidence and IoU thresholds. ByteTrack gives each object a persistent ID within its camera, and the counter turns those tracks into line-crossing and zone-based counts per camera. A pose estimation module detects COCO body keypoints on the same frames.

**Built for the edge.** Models export to ONNX and TensorRT, and the platform ships Docker images for NVIDIA Jetson Nano, Xavier and Orin. There is also a DeepStream integration that runs the pipeline as hardware-accelerated GStreamer and nvinfer stages. A hardware detection module profiles which accelerators a device has (CUDA, TensorRT, ONNX Runtime) so the same code picks the right path on a workstation GPU or a Jetson.

## Deployment and monitoring

The platform runs as a FastAPI service. Its API lets you add, change and remove cameras, start and stop each one, and read each camera's statistics, all over HTTP.

Everything is packaged with Docker Compose. The base profile starts only the API, which keeps a small device lean. A separate monitoring profile adds Prometheus and Grafana: every metric carries a camera label, so the Grafana dashboards show each camera on its own. The code is linted, type-checked and covered by an automated test suite.

## My role

This is my own project, and I built it end to end as its lead developer: the multi-camera runtime, the detection, tracking, counting and pose modules, the ONNX, TensorRT and DeepStream paths for Jetson, the API, and the Docker and monitoring setup.

## The outcome

The result is one platform instead of a script per camera: adding a camera is a configuration change, cameras share models instead of each loading their own, the same code runs on a development machine and on a Jetson, and every camera's statistics are in one place, through the API and the dashboards.

## What this means for your project

This is the kind of computer vision and edge AI work I do for Clients: taking a model that works in a notebook and turning it into a system that runs on your cameras and your hardware, reconnects when streams drop, and shows you how each camera is doing. The code is private, but I'm happy to show you a demo or walk you through it.
