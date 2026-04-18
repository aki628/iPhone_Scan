# ScanApp (LiDAR Point Cloud)

iPhone の LiDAR + ARKit を使って、深度取得、点群生成、フレーム統合、描画、保存までを段階的に実装する最小構成です。

## 技術スタック
- Swift
- SwiftUI
- ARKit (`sceneDepth` / `smoothedSceneDepth`)
- Metal / MetalKit (`MTKView` + point primitive)
- simd (座標変換)

## 段階実装

### Step 1: LiDAR 深度取得
- `ARSessionManager` で `ARWorldTrackingConfiguration` を起動
- `sceneDepth` / `smoothedSceneDepth` の利用可否を判定

完了確認:
- UI の `LiDAR対応` が `Yes`
- `状態` が `Running`

### Step 2: 深度から点群生成
- `DepthToPointCloudConverter` で depthMap を走査
- 内部パラメータを深度解像度へスケール
- カメラ座標→ワールド座標へ `camera.transform` で変換

完了確認:
- `最新フレーム点数` が 0 より大きい

### Step 3: 1フレーム点群描画
- `PointCloudRenderer` (Metal) で点プリミティブ描画

完了確認:
- 画面に点群が表示される

### Step 4: 点群統合
- `PointCloudAccumulator` で voxel hash 蓄積

完了確認:
- `統合点数` がフレーム進行で増える
- voxelサイズ変更で点数が変動する

### Step 5: UI 整備
- Start/Stop/Reset/Save
- Sampling stride / Voxel size 調整

完了確認:
- UI から各操作が機能する

### Step 6: 保存や拡張
- `PointCloudPLYWriter` で PLY(ASCII) 保存

完了確認:
- `Save PLY` 実行後にファイル名が表示される
- 外部ツールで点群が開ける

## 重要な実装上の注意
- 実機前提: iOS シミュレータでは LiDAR 深度取得不可
- LiDAR 非対応端末ではセッション開始を制限
- 深度画像とRGB画像は解像度が異なるため、`fx, fy, cx, cy` のスケーリングが必須
- 深度は画像座標系 (y-down, z-forward) なので、ARKit 座標系へ変換時に符号反転 (`y`, `z`) を行う
- 毎フレーム無制限蓄積は重いため voxel downsampling を採用
- 初期方針は ICP なし、ARKit camera pose ベース統合

## シミュレータと実機
- 実機必須:
  - 深度取得
  - 点群生成/統合
  - 実環境スキャン精度確認
- シミュレータで可能:
  - UI レイアウト確認
  - 保存エラー処理などの非LiDARロジック確認

## iPhone 実機へのビルド・インストール手順

### 前提
- macOS + Xcode (推奨: 最新安定版)
- Apple Developer アカウント (無料Personal Teamでも可)
- LiDAR 対応 iPhone (Pro 系) を推奨
- iOS 16 以降は端末で Developer Mode を有効化

### 1. Xcode プロジェクトを用意
1. Xcode で iOS App プロジェクトを作成 (SwiftUI / Swift)。
2. このリポジトリの `.swift` と `.metal` ファイルをプロジェクトに追加。
3. `Info.plist` に `Privacy - Camera Usage Description` (`NSCameraUsageDescription`) を追加。
4. Deployment Target を実機 iOS バージョンに合わせる。

### 2. 署名設定
1. iPhone を Mac に接続し、端末側で「このコンピュータを信頼」を許可。
2. Xcode の Target > Signing & Capabilities で `Team` を選択。
3. `Bundle Identifier` を一意な値に変更 (例: `com.yourname.ScanApp`)。
4. `Automatically manage signing` を有効化。

### 3. 実機ビルドとインストール
1. Xcode 上部の実行先を接続した iPhone に変更。
2. `Product > Build` でビルド確認。
3. `Run` を実行してインストール。
4. 初回起動時にカメラ権限を許可。

### 4. 端末側の初回許可 (必要な場合)
1. iPhone の `設定 > プライバシーとセキュリティ > デベロッパモード` を有効化。
2. `設定 > 一般 > VPNとデバイス管理` で開発者証明書を信頼。

### 5. 動作確認
1. アプリ起動後、UI で `LiDAR対応: Yes` と `状態: Running` を確認。
2. `最新フレーム点数` が増えることを確認。
3. `統合点数` が増加し、`Voxel` スライダ変更で点数が変化することを確認。
4. `Save PLY` 実行後、保存ファイル名が表示されることを確認。

### トラブルシュート
- `LiDAR対応: No` の場合: 端末が LiDAR 非対応。深度スキャン機能は制限される。
- 起動直後に落ちる場合: `NSCameraUsageDescription` 未設定の可能性。
- 署名エラーの場合: Team / Bundle Identifier / Developer Mode を再確認。
