# ADR 0001: 深度取得を Scene Depth ベースにする

## 背景
LiDAR 点群アプリでは、各フレームで安定して深度を取得し、画素単位で点群化する必要がある。ARKit では主に `sceneDepth` 系と `sceneReconstruction` 系の選択がある。

## 選択肢
1. `sceneDepth` / `smoothedSceneDepth` を直接使う
2. `sceneReconstruction(.mesh)` を使い、メッシュ頂点から点群化する
3. 2D特徴点 (`rawFeaturePoints`) を使う

## 採用した決定
`sceneDepth` を基本とし、対応端末では `smoothedSceneDepth` を優先利用する。

## 採用理由
- 画素ごとの深度値をそのまま点群化でき、実装が段階化しやすい
- Step 1〜4（取得→点群化→描画→統合）の進行に直接対応する
- ノイズはあるが、後段の voxel downsampling と組み合わせやすい

## 却下した案とその理由
- `sceneReconstruction(.mesh)`: 面表現が主目的で、初期目標の「深度→点群」検証ループが見えづらい
- `rawFeaturePoints`: 点数が少なく密な点群化に不向き

## 影響
- LiDAR 対応デバイス前提となる
- 深度画像の解像度とカメラ画像解像度差を考慮した内部パラメータスケーリングが必須
- `smoothedSceneDepth` 利用時は応答性より安定性を優先する

## 完了条件
- `ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)` の判定結果を UI で確認できる
- 対応端末で `sceneDepth` または `smoothedSceneDepth` が `nil` でないことをログまたはUIで確認できる
- LiDAR 非対応端末ではセッション開始を抑止し、制限メッセージが表示される
